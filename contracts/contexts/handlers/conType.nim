#
# Type invariants (Phase H)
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
# Type invariants (Phase H)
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
  ## The declared type's name from an ``nnkTypeDef`` (first child).
  let name = td[0]
  if name.kind == nnkIdent: result = $name
  elif name.kind == nnkSym: result = $name.strVal
  else: result = ""

proc typeFields(td: NimNode): seq[string] =
  ## Field names declared in an ``nnkObjectTy``'s record list. Each
  ## ``IdentDefs`` is ``[name1, ..., nameN, type, default]``; names are all but
  ## the last two children.
  result = @[]
  if td.kind != nnkTypeDef: return
  let obj = td[2]
  if obj.kind != nnkObjectTy: return
  if obj.len < 3: return
  let rec = obj[2]
  if rec.kind != nnkRecList: return
  for defs in rec.children:
    if defs.kind != nnkIdentDefs: continue
    let last = defs.len - 1
    if last < 2: continue
    for i in 0 ..< defs.len - 2:
      let name = defs[i]
      if name.kind == nnkIdent: result.add $name
      elif name.kind == nnkSym: result.add name.strVal

proc blockStatements(code: NimNode): NimNode =
  ## The statement list to scan for a ``contractual`` entity. For the block
  ## form ``contractual: <stmts>``, ``code`` is itself the ``nnkStmtList``; for
  ## the pragma form ``{.contractual.}`` on a routine, the statements are the
  ## routine body (a child ``nnkStmtList``).
  if code.kind == nnkStmtList: code
  else: code.findChild(it.kind == nnkStmtList)

proc collectTypeInvariants(code: NimNode): Table[string, TypeInvariant] =
  ## Walk the top-level statement list of a ``contractual`` block, pairing
  ## ``type T = object ...`` declarations with their ``invariant(T): ...``
  ## calls. Both must live in the same block (documented limitation).
  result = initTable[string, TypeInvariant]()
  let stmts = blockStatements(code)
  if stmts == nil: return
  # field lists keyed by type name, gathered from type declarations
  var fieldsByName = initTable[string, seq[string]]()
  # invariant bodies keyed by type name, gathered from invariant(T) calls
  var bodyByName = initTable[string, NimNode]()
  for child in stmts.children:
    if child.kind == nnkTypeSection:
      for td in child.children:
        if td.kind == nnkTypeDef:
          let nm = td.typeNameOf
          if nm.len > 0:
            fieldsByName[nm] = td.typeFields
    elif child.isTypeInvariantCall:
      let nm = $child[1]
      bodyByName[nm] = child[2]
  for nm, body in bodyByName:
    if not fieldsByName.hasKey(nm):
      error("type invariant for '" & nm &
        "' but no 'type " & nm & " = object' declared in this contractual block")
    result[nm] = (fields: fieldsByName[nm], body: body)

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
  result = body.copyNimNode
  for i in 0 ..< body.len:
    result.add rewriteFields(body[i], selfIdent, fields)