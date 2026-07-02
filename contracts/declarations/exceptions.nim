
type
  ContractDefect* = object of Defect ## \
    ## violation of any contract at runtime
  CustomContractDefect* = object of ContractDefect ## \
    ## violation of a custom contract (promise)
  PreConditionDefect* = object of ContractDefect ## \
    ## violation of a requirement
  PostConditionDefect* = object of ContractDefect ## \
    ## violation of an assurance
  LoopInvariantDefect* = object of ContractDefect ## \
    ## violation of a loop/iterator invariant
  LoopVariantDefect* = object of ContractDefect ## \
    ## violation of a loop variant: the variant did not strictly decrease (and
    ## stay non-negative) across an iteration, so termination is not established
  ContractCaseDefect* = object of ContractDefect ## \
    ## violation of a contract-cases clause: not exactly one case guard held at
    ## exit (zero -- completeness, or more than one -- disjointness), so no
    ## unique case applied
  InvariantDefect* = object of ContractDefect ## \
    ## violation of a type invariant (checked at entry/exit of routines
    ## attached to the type and after construction)
  ExceptionContractDefect* = object of ContractDefect ## \
    ## violation of an exception contract: a ``throw(E): cond`` clause declared
    ## that ``E`` may escape only when ``cond`` holds, but ``E`` escaped while
    ## ``cond`` was false.
