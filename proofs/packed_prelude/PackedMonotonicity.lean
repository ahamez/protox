module

public meta import Lean
public import Lynx

public section
namespace Packed
open Lean.Order

-- Prove the fall-through once, then use its monotonicity as a hypothesis
-- at each failed bit match in this clause.
theorem throughClause {α β : Type} [PartialOrder α] [PartialOrder β]
    (branch : α → (Unit → β) → β) (next : α → Unit → β)
    (tail : monotone next)
    (head : ∀ k : α → Unit → β, monotone k → monotone (fun f => branch f (k f))) :
    monotone (fun f => branch f (next f)) := head next tail

open Lean Meta Elab Tactic in
elab "factor_clause" : tactic => liftMetaTactic fun goal => goal.withContext do
  let t ← instantiateMVars (← goal.getType)
  let_expr Lean.Order.monotone _ _ _ _ fn := t | failure
  let .lam name ty body binder := fn | failure
  let .app (.app wrapper branch) next := body | failure
  unless wrapper.getAppFn.isLambda do failure
  let proof ← mkAppM ``throughClause #[.lam name ty branch binder, .lam name ty next binder]
  goal.apply proof

open Lean Meta Elab Tactic in
elab "local_continuation" : tactic => withMainContext do
  let t ← instantiateMVars (← getMainTarget)
  let_expr Lean.Order.monotone _ _ _ _ fn := t | failure
  unless fn.isLambda && fn.bindingBody!.headBeta.getAppFn.isFVar do failure
  evalTactic (← `(tactic| apply Lean.Order.monotone_apply; assumption))

macro "packed_monotonicity" : tactic => `(tactic|
  repeat' first
    | factor_clause
    | local_continuation
    | monotonicity)

end Packed
