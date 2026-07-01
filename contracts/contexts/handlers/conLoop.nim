
#
# Loops
#
proc loopContract(this: NimNode): NimNode =
   contextHandle(this, @ContractKeywordsIter) do (it: Context):
      if it.inv != nil:
         let boundedFlag = boundedFlagDecl()
         let oldValuesDecl = getOldValues(it.inv).reduceOldValues
         it.inv = contractInstance(
           ident(LoopInvariantDefect.name), it.inv).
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
