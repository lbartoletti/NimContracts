
#
# finding contracts
#
proc findContract(thisNode: NimNode,
                  invs: Table[string, TypeInvariant] = initTable[string,
                      TypeInvariant]()): NimNode =
  ## Finds contractual entities inside 'contractual' block.
  ##
  ## ``invs`` is the type-invariant map built by the ``contractual`` macro's
  ## pre-scan (issue #H): routines whose signature touches a type with an
  ## invariant get checks injected (see ``conProc``). It is threaded through
  ## the recursion so nested ``proc``/``func``/``converter``/``method``
  ## definitions inherit the enclosing block's invariants. Limitation (v1):
  ## ``invs`` is *not* passed down into ``iterator``/``while``/``for`` --
  ## type-invariant checks are not injected for iterator or loop parameters.
  result = thisNode
  case result.kind:
  of nnkProcDef, nnkFuncDef, nnkConverterDef, nnkMethodDef:
    # `func` (nnkFuncDef) is a noSideEffect proc; handled identically.
    result = proceduralContract(result, invs)
  of nnkIteratorDef:
    result = iteratorContract(result)
  of nnkWhileStmt, nnkForStmt:
    result = loopContract(result)
  of nnkCall:
    if result[0].kind in {nnkIdent, nnkSym} and $result[0] == keyCust:
      hint(HintMsgCustomContractUsed % [result.lineinfo])
      result = contractInstance(
        ident(CustomContractDefect.name), result[1])
    elif result.isThrowCall:
      # ``throw(E): cond`` is consumed by ``conProc`` at the top of a routine
      # body. Reaching here means it is misplaced (top-level block, nested in a
      # non-routine construct, or in an iterator/loop -- unsupported in v1).
      error("throw(E): cond may only be used inside a proc/func/method/converter",
            result)
    elif result.isCasesCall:
      # ``cases:`` is consumed by ``conProc`` at the top of a routine body.
      # Reaching here means it is misplaced (top-level block, nested in a
      # non-routine construct, or in an iterator/loop -- unsupported in v1).
      error("cases: may only be used inside a proc/func/method/converter",
            result)
  else:
    for i in 0 .. thisNode.len - 1:
      result[i] = findContract(result[i], invs)


macro contractual*(code: untyped): untyped =
  ## Creates a block with contractual syntax enabled.
  ## Example:
  ##
  ## .. code-block:: nim
  ##  proc checkedWrite(s: Stream; x: string)
  ##                   {.contractual, inline.} =
  ##    require:
  ##      not s.closed
  ##    body:
  ##      write(s, x)
  ##
  ## While many contractual features could be possible
  ## without an outside 'contractual' block, it is needed
  ## to check syntax (as one of the main reasons for using
  ## contracts is clarity).
  ##
  ## If future versions of Nim language will enable custom
  ## multi-block macros (similar to if-else), this macro will stop
  ## affecting compilation process and therefore get deprecated.
  ##
  ## Type invariants: a top-level ``invariant(T): <expr>`` call in
  ## the block declares an invariant over ``T``'s fields; it is pre-scanned
  ## into a map and stripped from the block, then routines touching ``T`` get
  ## the invariant checked at entry/exit automatically.
  let invs = collectTypeInvariants(code)
  stripTypeInvariantCalls(code)
  let ghostSyms = collectGhostSyms(code)
  if ghostSyms.len > 0: checkGhostLeaks(code, ghostSyms)
  result = findContract(code, invs)
