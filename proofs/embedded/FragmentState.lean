module

public import Elixir.FragmentAudit.Item
import Lean

open Lynx Lynx.Term.Bitstring

namespace FragmentState

attribute [local cbv_eval] Elixir.FragmentAudit.Item.«parse_key_value/2».eq_def

def wire (bytes : List UInt8) : Term :=
  .bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)

def get (key : String) (term : Term) : Except Exception Term :=
  Erlang.erlang.«map_get/2» (.atom key) term

set_option maxHeartbeats 8000000
set_option cbv.maxSteps 2000000
set_option maxRecDepth 8192

def state (count samples unknown : Term) : Term :=
  .map [(.atom "count", count), (.atom "samples", samples), (.atom "__uf__", unknown),
    (.atom "__struct__", .atom "Elixir.FragmentAudit.Item")]

def observe_state (item : Term) : Except Exception (Term × Term × Term) := do
  pure (← get "count" item, ← get "samples" item, ← get "__uf__" item)

private theorem reverse_onto (xs : List Term) (tail : List Term) :
    Erlang.lists.«reverse/2» (.list xs) (.list tail) = .ok (.list (xs.reverse ++ tail)) := by
  induction xs generalizing tail with
  | nil => rfl
  | cons x xs ih =>
    change Erlang.lists.«reverse/2» (.list xs) (.list (x :: tail)) =
      .ok (.list ((x :: xs).reverse ++ tail))
    rw [ih, List.reverse_cons, List.append_assoc]
    rfl

-- Keep symbolic proper tails intact during evaluation of the translated code.
@[cbv_opaque] private def properTail (xs : List Term) : Term := .list xs

@[local cbv_eval] private theorem properTail_nil : properTail [] = .nil := rfl

@[local cbv_eval] private theorem properTail_singleton (a : Term) :
    properTail [a] = .cons a .nil := rfl

private theorem list_two_or_more (a b : Term) (xs : List Term) :
    Term.list (a :: b :: xs) = .cons a (.cons b (properTail xs)) := rfl

@[local cbv_eval] private theorem reverse_two_or_more (a b : Term) (xs : List Term) :
    Erlang.lists.«reverse/1» (.cons a (.cons b (properTail xs))) =
      .ok (properTail (xs.reverse ++ [b, a])) := by
  cases xs with
  | nil => rfl
  | cons x xs =>
    change Erlang.lists.«reverse/2» (.list (x :: xs)) (.list [b, a]) = _
    exact reverse_onto _ _

attribute [local cbv_opaque] Erlang.lists.«reverse/1»

theorem finalizer_orders_lists (count : Term) (samples unknown : List Term) :
    (Elixir.FragmentAudit.Item.«__finish_decode__/1»
        (state count (.list samples) (.list unknown)) >>= observe_state) =
      .ok (count, .list samples.reverse, .list unknown.reverse) := by
  change _ = (Except.ok (count, properTail samples.reverse, properTail unknown.reverse) :
    Except Exception (Term × Term × Term))
  rcases samples with _ | ⟨a, _ | ⟨b, xs⟩⟩ <;>
    rcases unknown with _ | ⟨c, _ | ⟨d, ys⟩⟩
  all_goals
    try rw [list_two_or_more a b xs]
    try rw [list_two_or_more c d ys]
    try simp only [List.reverse_cons, List.append_assoc, List.singleton_append]
    cbv

theorem omitted_count_and_existing_samples_survive (count samples unknown : Term) :
    (Elixir.FragmentAudit.Item.«__decode_fragment__/2» (wire [21, 3, 0, 0, 0])
        (state count samples unknown) >>= observe_state) =
      .ok (count, .cons (.integer 3) samples, unknown) := by
  cbv

theorem explicit_zero_overwrites_existing_count (count samples unknown : Term) :
    (Elixir.FragmentAudit.Item.«__decode_fragment__/2» (wire [13, 0, 0, 0, 0])
        (state count samples unknown) >>= observe_state) =
      .ok (.integer 0, samples, unknown) := by
  cbv

open Lean Elab Command in
run_cmd do
  for law in [``finalizer_orders_lists, ``omitted_count_and_existing_samples_survive,
      ``explicit_zero_overwrites_existing_count] do
    for axiomName in ← collectAxioms law do
      unless axiomName ∈ [``propext, ``Quot.sound, ``Classical.choice] do
        throwError "{law} depends on {axiomName}"

end FragmentState
