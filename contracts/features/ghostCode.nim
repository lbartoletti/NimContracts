#
# Ghost code-related
#

template ghostly(): untyped =
  ## The conditions which should be fulfilled for ghost code
  ## to be turned on.
  (not defined(release)) and compileOption("assertions")

template ghost*(code: untyped): untyped =
  ## Marks `ghost code`, only used for tests and static analysis.
  ## It can be turned off by using the ``-d:release`` mode or
  ## turning the ``assertions`` compiler flag to "off" state.
  ## Example:
  ##
  ## .. code-block:: nim
  ##  ghost:
  ##    var Gflag: bool = true
  ##
  ##  contractual:
  ##    proc safeOpen() =
  ##      require:   Gflag
  ##      ensure:  not Gflag
  ##      body:       ...
  ##
  ##    proc safeClose() =
  ##      require: not Gflag
  ##      ensure:    Gflag
  ##      body:       ...
  ##
  ##  safeOpen()   # valid if contracts fulfilled
  ##  # another safeOpen() would be invalid
  ##  safeClose()  # valid, ready for another safeOpen()
  ##
  ## As both ghost code and contracts are assertion-lived,
  ## release code will be equivalent to:
  ##
  ## .. code-block:: nim
  ##  proc safeOpen()  = ...
  ##  proc safeClose() = ...
  ##
  ##  safeOpen()
  ##  safeClose()
  ##
  ## Ghost code should only be used in other ghost code,
  ## contracts or any other assertion-lived code.
  when ghostly:
    code

template ghost*(code1, code2: untyped): untyped =
  ## Same as ghost but handles non-ghost context too.
  ## Usage discouraged.
  when ghostly:
    code1
  else:
    code2

template foldToBool(cond: static[bool]): bool {.used.} =
  ## Helper for the const-fold proof mode. Binding ``cond`` against a
  ## ``static[bool]`` parameter forces Nim to constant-fold it: the call only
  ## compiles when ``cond`` is a compile-time-known bool. Used via ``compiles``
  ## to distinguish provably-true / provably-false / non-constant conditions,
  ## then to read the folded value back. Not part of the public API.
  cond

#
# Ghost discipline
#
# A symbol declared in a ``ghost:`` block (a ``ghost var``/``ghost let``/
# ``ghost const``/``ghost proc``/``ghost func``/...) may be referenced only from
# contracts (``require:``/``ensure:``/``cases:``/``throw:``/``invariant:``/
# ``variant:``/``promise:``/``modifies:``) and from other ``ghost:`` blocks. It
# must NOT be referenced from the real ``body:``: the ghost declaration
# compiles away in release, so such a leak compiles fine in debug but surfaces
# as a confusing ``undeclared identifier`` only in release. The ``contractual``
# macro rejects the leak at compile time in debug, naming the symbol.
#
# Scope: ghost declarations visible to the macro are those inside the
# ``contractual`` block (block form) or inside the routine body (pragma form).
# Ghost declarations placed as siblings OUTSIDE the block are not visible to
# the macro and are therefore not disciplined (documented limitation). Matching
# is by name; a local in the body that shadows a ghost name is flagged as a
# leak (conservative over-approximation) -- do not shadow ghost names.

proc isGhostCall(n: NimNode): bool =
  ## Whether ``n`` is a ``ghost: <block>`` call:
  ## ``Call[Ident "ghost", StmtList[...]]``.
  if n.kind != nnkCall: return false
  if n.len != 2: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != "ghost": return false
  if n[1].kind != nnkStmtList: return false
  result = true

const routineDefKinds = {nnkProcDef, nnkFuncDef, nnkConverterDef, nnkMethodDef,
    nnkIteratorDef, nnkTemplateDef, nnkMacroDef, nnkLambda, nnkDo}

# Heads of contract-section calls that are legitimate ghost-reference sites
# (contracts are assertion-lived, like ghost code). ``body`` is handled
# separately (it is the real code); ``cases``/``throw``/``modifies`` are not
# Keyword enum entries (they are pre-scanned) so they are listed by string.
const contractSectionHeads = ["require", "ensure", "invariant", "variant",
    "promise", "cases", "throw", "modifies"]

proc isContractSectionCall(n: NimNode): bool =
  if n.kind != nnkCall: return false
  if n.len < 1: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  result = ($n[0]) in contractSectionHeads

proc isBodyCall(n: NimNode): bool =
  if n.kind != nnkCall: return false
  if n.len != 2: return false
  if n[0].kind notin {nnkIdent, nnkSym}: return false
  if ($n[0]) != ($keyImpl): return false
  if n[1].kind != nnkStmtList: return false
  result = true

proc declNameOf(nameNode: NimNode): string =
  ## The declared name from a var/let/const IdentDefs name slot or a routine /
  ## type definition head. Handles plain idents, exported ``*`` postfixes,
  ## syms, quoted names and a pragma-annotated name (``x {.used.}``);
  ## returns ``""`` for anything unrecognised.
  var n = nameNode
  if n.kind == nnkPragmaExpr and n.len >= 1: n = n[0]
  if n.kind == nnkIdent: result = $n
  elif n.kind == nnkSym: result = n.strVal
  elif n.kind == nnkPostfix and n.len == 2 and n[1].kind == nnkIdent:
    result = $n[1]
  elif n.kind == nnkAccQuoted and n.len == 1: result = $n[0]
  else: result = ""

proc collectGhostDeclNames(stmts: NimNode, syms: var seq[string]) =
  ## Collect names declared in a ``ghost:`` block's statements: vars/lets/
  ## consts, routines (proc/func/converter/method/iterator/template) and types.
  for child in stmts.children:
    case child.kind
    of nnkVarSection, nnkLetSection, nnkConstSection:
      for defs in child.children:
        if defs.kind notin {nnkIdentDefs, nnkConstDef} or defs.len < 3: continue
        for i in 0 ..< defs.len - 2:
          let name = declNameOf(defs[i])
          if name.len > 0: syms.add name
    of nnkProcDef, nnkFuncDef, nnkConverterDef, nnkMethodDef, nnkIteratorDef,
       nnkTemplateDef, nnkMacroDef:
      if child.len < 1: continue
      let name = declNameOf(child[0])
      if name.len > 0: syms.add name
    of nnkTypeSection:
      for td in child.children:
        if td.kind != nnkTypeDef or td.len < 1: continue
        let name = declNameOf(td[0])
        if name.len > 0: syms.add name
    else: discard

proc collectGhostSyms(n: NimNode, syms: var seq[string]) =
  ## Walk the block and collect names declared in any ``ghost:`` block (at any
  ## depth, including those nested in routine bodies). Does not descend into a
  ## ghost block's children beyond its declarations -- nested non-ghost code
  ## there is not a ghost declaration site.
  if n.isGhostCall:
    collectGhostDeclNames(n[1], syms)
    return
  for child in n.children: collectGhostSyms(child, syms)

proc checkGhostLeaks(n: NimNode, syms: seq[string]) {.compileTime.}

proc scanRealBody(n: NimNode, syms: seq[string]) {.compileTime.} =
  ## Scan a real-code subtree (the ``body:`` section, a top-level non-ghost
  ## statement, or a non-contractual routine body) for references to ghost
  ## symbols. ``ghost:`` blocks inside it are allowed (skipped); nested
  ## routine definitions are checked separately (their own contracts allowed,
  ## their own ``body:`` forbidden).
  if n.isGhostCall: return
  if n.isContractSectionCall: return
  if n.kind in routineDefKinds:
    checkGhostLeaks(n, syms)
    return
  if n.kind == nnkDotExpr:
    # only the receiver is a reference; the selector (n[1]) is a field name.
    if n.len > 0: scanRealBody(n[0], syms)
    return
  if n.kind == nnkObjConstr:
    # n[0] is the constructed type (a real reference); each other child is an
    # ``ExprColonExpr(fieldName, value)`` -- only the value is a reference.
    if n.len > 0: scanRealBody(n[0], syms)
    for i in 1 ..< n.len:
      let field = n[i]
      if field.kind == nnkExprColonExpr and field.len == 2:
        scanRealBody(field[1], syms)
      else:
        scanRealBody(field, syms)
    return
  if n.kind in {nnkCall, nnkCommand}:
    # a named argument is ``ExprEqExpr(paramName, value)`` -- only the value
    # is a reference; the callee (index 0) is scanned normally.
    for i in 0 ..< n.len:
      let arg = n[i]
      if i > 0 and arg.kind == nnkExprEqExpr and arg.len == 2:
        scanRealBody(arg[1], syms)
      else:
        scanRealBody(arg, syms)
    return
  if n.kind == nnkIdent and ($n) in syms:
    error("ghost symbol '" & $n & "' must not be referenced in the real body; " &
          "use a `ghost:` block or move the reference to a contract clause", n)
  for child in n.children: scanRealBody(child, syms)

proc checkGhostLeaks(n: NimNode, syms: seq[string]) {.compileTime.} =
  ## Walk the block and reject ghost-symbol references in real code. For each
  ## routine, its contract-section calls (``require:``/``ensure:``/...) and
  ## ``ghost:`` blocks are allowed ghost-reference sites; its ``body:`` section
  ## (and any non-contractual real statement) is scanned for leaks.
  if n.kind in routineDefKinds:
    let body = n[n.len - 1]
    if body.kind == nnkStmtList:
      for stmt in body.children:
        if stmt.isGhostCall: continue
        if stmt.isContractSectionCall: continue
        if stmt.isBodyCall:
          scanRealBody(stmt[1], syms)
        else:
          scanRealBody(stmt, syms)
    return
  if n.kind == nnkStmtList:
    for stmt in n.children:
      if stmt.isGhostCall: continue
      if stmt.kind in routineDefKinds:
        checkGhostLeaks(stmt, syms)
      else:
        scanRealBody(stmt, syms)
    return
  for child in n.children: checkGhostLeaks(child, syms)

proc collectGhostSyms*(n: NimNode): seq[string] {.compileTime.} =
  ## Pre-scan the ``contractual`` block for ghost-declared symbol names.
  result = @[]
  collectGhostSyms(n, result)
