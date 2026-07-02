#
# Loops
#
proc loopContract(this: NimNode): NimNode =
   contextHandle(this, @ContractKeywordsIter) do (it: Context):
      # Iteration counter: declared when either a loop invariant or a loop
      # variant is present (both report the iteration count on violation). It
      # lives in ``it.head`` (before the loop, unwrapped) and is incremented at
      # the end of each iteration, before the invariant/variant checks, so a
      # violation reports the iteration it occurred on.
      let wantCounter = it.inv != nil or it.variant != nil
      var counterSym: NimNode = nil
      if wantCounter:
         let counterDecl = iterCounterDecl()
         counterSym = counterDecl.getCounterSym
         it.head.add counterDecl
         it.impl.add incCounter(counterSym)

      if it.inv != nil:
         let boundedFlag = boundedFlagDecl()
         let oldValuesDecl = getOldValues(it.inv).reduceOldValues
         it.inv = contractInstance(
           ident(LoopInvariantDefect.name), it.inv,
           counterCtxMsg(counterSym)).
           markBoundageDependent(boundedFlag.getFlagSym)
         it.impl.add it.inv
         if oldValuesDecl != nil:
            # Declarations live in ``it.head`` (emitted before the loop,
            # unwrapped) rather than ``it.pre``: ``handle`` wraps ``it.pre``
            # as a precondition condition (``if not (pre): raise``), which would
            # apply ``not`` to a ``var`` declaration and fail to type-check.
            it.head.add oldValuesDecl
            it.head.add boundedFlag
            it.impl.add updateOldValues(oldValuesDecl)
            it.impl.add updateFlag(boundedFlag.getFlagSym)

      if it.variant != nil:
         # Loop variant (Phase M, SPARK ``Loop_Variant``): a single integer
         # expression that must strictly decrease and stay >= 0 across each
         # iteration, establishing termination. SPARK proves it; we check at
         # runtime. The previous value is carried across iterations via
         # ``prevVariant`` (declared before the loop) and a ``havePrevVariant``
         # flag (the first iteration has no predecessor to compare against, so
         # only the non-negativity + decrease is checked from the 2nd on).
         let vexprs = it.variant
         if vexprs.len != 1:
            error("variant: expects exactly one expression (the loop variant)",
                  it.variant)
         let vExpr = vexprs[0]
         let prevSym = genSym(nskVar, "prevVariant")
         let haveSym = genSym(nskVar, "havePrevVariant")
         let curSym = genSym(nskLet, "curVariant")
         # head: var prevVariant = 0; var havePrevVariant = false
         it.head.add newVarStmt(prevSym, newIntLitNode(0))
         it.head.add newVarStmt(haveSym, ident"false")
         # impl (end of each iteration): evaluate the variant against the
         # previous iteration's value. v1: the variant must be an ``int``
         # expression (``prevVariant`` is typed ``int``); re-evaluated each
         # iteration, so it must be pure.
         let curDecl = newLetStmt(curSym, vExpr.copyNimTree)
         let baseMsg = "broke variant '" & vExpr.repr &
                       "' (must strictly decrease and stay >= 0)"
         let msg = strConcat(newLit(baseMsg), counterCtxMsg(counterSym))
         # Non-negativity is checked on EVERY iteration, including the first
         # (a variant that starts negative must be caught immediately).
         # Strict decrease can only be checked from the 2nd iteration on --
         # the first has no predecessor -- so it stays guarded by ``haveSym``.
         let negCond = infix(curSym, "<", newIntLitNode(0))
         let decrCond = infix(curSym, ">=", prevSym)
         let negRaise = newNimNode(nnkRaiseStmt).add(
            newCall(ident"newException", ident(LoopVariantDefect.name), msg))
         let decrRaise = newNimNode(nnkRaiseStmt).add(
            newCall(ident"newException", ident(LoopVariantDefect.name), msg.copyNimTree))
         let negCheck = newIfStmt((negCond, negRaise))
         let guardedDecrCheck = newIfStmt((haveSym, newIfStmt((decrCond, decrRaise))))
         it.impl.add curDecl
         it.impl.add negCheck
         it.impl.add guardedDecrCheck
         it.impl.add newAssignment(haveSym, ident"true")
         it.impl.add newAssignment(prevSym, curSym)