#
# Type invariants
#
# A type declares an invariant over its fields with a top-level
# ``invariant(T): <expr over fields>`` call inside a ``contractual`` block. The
# ``contractual`` macro pre-scans the block to build a ``TypeInvariant`` map,
# strips those calls, then injects invariant checks into the routines of the
# same block whose signature touches ``T`` (handled in ``conProc``).
#
# Matching is by type name (string): aliases/generics and types declared in a
# different ``contractual`` block are not supported (documented limitation).
#

proc isTypeInvariantCall(n: NimNode): bool =
  ## Whether ``n`` is a top-level ``invariant(T): <expr>`` call:
  ## ``Call[Ident "invariant", Ident "T", StmtList[...]]``.
  if n.kind != nnkCall: return false
  if n.len != 3: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != $keyInv: return false
  if n[1].kind notin {nnkIdent, nnkSym}: return false
  if n[2].kind != nnkStmtList: return false
  result = true

proc typeNameOf(td: NimNode): string =
  ## The declared type's name from an ``nnkTypeDef`` (first child), unwrapping
  ## an export marker (``T*`` -> ``nnkPostfix``) and/or a pragma
  ## (``T {.foo.}`` -> ``nnkPragmaExpr``) around the name, so exported and
  ## pragma-annotated types are registered correctly.
  var name = td[0]
  while name.kind in {nnkPostfix, nnkPragmaExpr}:
    if name.kind == nnkPostfix:
      if name.len < 2: break
      name = name[^1]
    else:
      if name.len < 1: break
      name = name[0]
  if name.kind == nnkIdent: result = $name
  elif name.kind == nnkSym: result = $name.strVal
  else: result = ""

proc collectRecFields(rec: NimNode, result: var seq[string]) =
  ## Recursively collect field names from a record-list subtree: plain
  ## ``IdentDefs``, and variant-object shapes (``case``/``when`` inside an
  ## object definition) -- ``nnkRecCase`` (discriminator + each
  ## ``of``/``else`` branch's fields) and ``nnkRecWhen`` (each
  ## elif/else branch's fields), so ``invariant(T)`` can reference a
  ## discriminated-union field.
  if rec == nil: return
  case rec.kind
  of nnkRecList:
    for child in rec.children: collectRecFields(child, result)
  of nnkIdentDefs:
    if rec.len < 3: return
    for i in 0 ..< rec.len - 2:
      let name = rec[i]
      if name.kind == nnkIdent: result.add $name
      elif name.kind == nnkSym: result.add name.strVal
  of nnkRecCase:
    for child in rec.children: collectRecFields(child, result)
  of nnkOfBranch:
    if rec.len > 0: collectRecFields(rec[rec.len - 1], result)
  of nnkElifBranch:
    if rec.len > 1: collectRecFields(rec[1], result)
  of nnkElse:
    if rec.len > 0: collectRecFields(rec[0], result)
  of nnkRecWhen:
    for branch in rec.children: collectRecFields(branch, result)
  else: discard

proc typeFields(td: NimNode): seq[string] =
  ## Field names declared in an ``nnkObjectTy``'s record list (including
  ## variant-object ``case``/``when`` branches, see ``collectRecFields``).
  result = @[]
  if td.kind != nnkTypeDef: return
  let obj = td[2]
  if obj.kind != nnkObjectTy: return
  if obj.len < 3: return
  collectRecFields(obj[2], result)

proc isPlainObjectTypeDef(td: NimNode): bool =
  ## Whether ``td`` is ``type T = object ...`` (a plain object, not
  ## ``ref object``, ``distinct``, ``tuple`` or ``enum``). Type invariants
  ## are only supported on plain objects: ``typeFields``/``parentTypeOf``
  ## look at ``td[2] == nnkObjectTy``, so a ``ref object`` (``td[2] == nnkRefTy``)
  ## would silently yield no fields and a broken invariant. The guard in
  ## ``collectTypeInvariants`` turns that into a clear error instead.
  if td.kind != nnkTypeDef: return false
  if td.len < 3: return false
  result = td[2].kind == nnkObjectTy

proc blockStatements(code: NimNode): NimNode =
  ## The statement list to scan for a ``contractual`` entity. For the block
  ## form ``contractual: <stmts>``, ``code`` is itself the ``nnkStmtList``; for
  ## the pragma form ``{.contractual.}`` on a routine, the statements are the
  ## routine body (a child ``nnkStmtList``).
  if code.kind == nnkStmtList: code
  else: code.findChild(it.kind == nnkStmtList)

proc parentTypeOf(td: NimNode): string =
  ## The parent type name from ``type T = object of Parent``,
  ## or ``""`` when there is no parent. The parent lives in the ``nnkObjectTy``'s
  ## ``nnkOfInherit`` child (verified on Nim 2.2.10: ``ObjectTy =
  ## [nnkEmpty (pragmas), nnkOfInherit[parent], nnkRecList]``). A complex parent
  ## expression (generics, qualified name) is not supported -- only a plain
  ## inherited parent name is recognized; matching is by name and
  ## same-block only (documented limitation).
  result = ""
  if td.kind != nnkTypeDef: return
  if td.len < 3: return
  let obj = td[2]
  if obj.kind != nnkObjectTy: return
  if obj.len < 2: return
  let inh = obj[1]
  if inh.kind != nnkOfInherit: return
  if inh.len < 1: return
  if inh[0].kind notin {nnkIdent, nnkSym}: return
  result = $inh[0]

proc effectiveInvariant(t: string,
                        ownFields: Table[string, seq[string]],
                        parentOf: Table[string, string],
                        ownInvBody: Table[string, NimNode]): TypeInvariant =
  ## The inherited+own invariant for type ``t``: walk the parent chain root-first,
  ## conjoining (AND) each ancestor's invariant that declares one and unioning
  ## their fields (so ``rewriteFields`` can rewrite every field referenced in the
  ## combined body). A type with no own invariant but an invariant-bearing
  ## ancestor still gets a result (it inherits the ancestor's invariant).
  result = (fields: @[], body: nil)
  var chain: seq[string] = @[t]
  var cur = t
  var seen: seq[string] = @[t]  # guard against cycles in the parent map
  while parentOf.hasKey(cur):
    cur = parentOf[cur]
    if cur in seen: break
    seen.add(cur)
    chain.add(cur)
  var body: NimNode = nil
  var fields: seq[string] = @[]
  for i in countdown(chain.len - 1, 0):  # root first -> parent AND child
    let name = chain[i]
    if ownFields.hasKey(name):
      for f in ownFields[name]:
        if f notin fields: fields.add(f)
    if ownInvBody.hasKey(name):
      let b = ownInvBody[name]
      body = if body == nil: b else: infix(body, "and", b)
  result = (fields, body)

proc collectTypeInvariants(code: NimNode): Table[string, TypeInvariant] =
  ## Walk the top-level statement list of a ``contractual`` block, pairing
  ## ``type T = object ...`` declarations with their ``invariant(T): ...``
  ## calls. Both must live in the same block (documented limitation). A subtype
  ## ``object of Parent`` inherits the parent's invariant: the
  ## effective invariant is the parent's conjoined with the child's, and a
  ## subtype with no own invariant still inherits the parent's.
  result = initTable[string, TypeInvariant]()
  let stmts = blockStatements(code)
  if stmts == nil: return
  var ownFields = initTable[string, seq[string]]()
  var parentOf = initTable[string, string]()
  var ownInvBody = initTable[string, NimNode]()
  var isPlainObject = initTable[string, bool]()
  for child in stmts.children:
    if child.kind == nnkTypeSection:
      for td in child.children:
        if td.kind == nnkTypeDef:
          let nm = td.typeNameOf
          if nm.len > 0:
            ownFields[nm] = td.typeFields
            isPlainObject[nm] = td.isPlainObjectTypeDef
            let parent = td.parentTypeOf
            if parent.len > 0:
              parentOf[nm] = parent
    elif child.isTypeInvariantCall:
      let nm = $child[1]
      if ownInvBody.hasKey(nm):
        error("duplicate 'invariant(" & nm &
          ")' in this contractual block; combine into a single clause", child)
      ownInvBody[nm] = child[2]
  # an invariant(T) with no matching type decl is an error (unchanged).
  # an invariant(T) on a non-plain-object (ref object, distinct, tuple, enum)
  # is a silent footgun: typeFields/parentTypeOf see no nnkObjectTy, so the
  # invariant would compile to a broken/no-op check. Reject it clearly (B2).
  for nm, body in ownInvBody:
    if not ownFields.hasKey(nm):
      error("type invariant for '" & nm &
        "' but no 'type " & nm & " = object' declared in this contractual block")
    elif not isPlainObject[nm]:
      error("type invariant for '" & nm & "' requires 'type " & nm &
        " = object ...'; 'ref object', 'distinct', 'tuple' and 'enum' are not supported")
  # effective invariant for every declared type that has one (own or inherited).
  for nm in ownFields.keys:
    let ti = nm.effectiveInvariant(ownFields, parentOf, ownInvBody)
    if ti.body != nil:
      result[nm] = ti

proc stripTypeInvariantCalls(code: NimNode) =
  ## Remove top-level ``invariant(T): ...`` calls from a ``contractual`` block
  ## in place: they are declarations consumed by ``collectTypeInvariants``,
  ## not statements that should reach the output (``invariant`` is not a
  ## defined routine outside the macro).
  let stmts = blockStatements(code)
  if stmts == nil: return
  var i = 0
  while i < stmts.len:
    if stmts[i].isTypeInvariantCall:
      stmts.del(i)
    else:
      i += 1

proc rewriteFields(body, selfIdent: NimNode,
                   fields: seq[string]): NimNode {.compileTime.} =
  ## Rewrite every field-name ident in ``body`` into ``self.<field>`` for the
  ## instance ``selfIdent``. The selector (right-hand side) of a ``DotExpr`` is
  ## left untouched: ``a.b`` -> ``self.a.b`` (``b`` is a field of ``a``, not of
  ## ``T``); ``len(items)`` -> ``len(self.items)``. A bare field ``x`` ->
  ## ``self.x``.
  if body.kind == nnkIdent and ($body) in fields:
    return newNimNode(nnkDotExpr).add(selfIdent, body)
  if body.kind == nnkDotExpr:
    # only rewrite the receiver (LHS), never the selector (RHS)
    result = body.copyNimNode
    result.add rewriteFields(body[0], selfIdent, fields)
    result.add body[1]
    return
  if body.kind in {nnkExprColonExpr, nnkExprEqExpr} and body.len == 2:
    # object-constructor field (``Box(x: x)``) / named argument
    # (``f(x = x)``): rewrite only the value, never the field/param label.
    result = body.copyNimNode
    result.add body[0]
    result.add rewriteFields(body[1], selfIdent, fields)
    return
  result = body.copyNimNode
  for i in 0 ..< body.len:
    result.add rewriteFields(body[i], selfIdent, fields)