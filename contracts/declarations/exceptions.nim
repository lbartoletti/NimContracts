
type
  ContractDefect*       = object of Defect ## \
    ## violation of any contract at runtime
  CustomContractDefect* = object of ContractDefect ## \
    ## violation of a custom contract (promise)
  PreConditionDefect*   = object of ContractDefect ## \
    ## violation of a requirement
  PostConditionDefect*  = object of ContractDefect ## \
    ## violation of an assurance
  LoopInvariantDefect*  = object of ContractDefect ## \
    ## violation of a loop/iterator invariant
  InvariantDefect*     = object of ContractDefect ## \
    ## violation of a type invariant (checked at entry/exit of routines
    ## attached to the type and after construction)
  ExceptionContractDefect* = object of ContractDefect ## \
    ## violation of an exception contract: a ``throw(E): cond`` clause declared
    ## that ``E`` may escape only when ``cond`` holds, but ``E`` escaped while
    ## ``cond`` was false.
