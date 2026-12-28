module

public import Elixir.FragmentAudit.Record
import Lean

open Lynx Lynx.Term.Bitstring

namespace FragmentLaws

attribute [local cbv_eval] Elixir.FragmentAudit.Item.«parse_key_value/2».eq_def
attribute [local cbv_eval] Elixir.FragmentAudit.Record.«parse_key_value/2».eq_def

def wire (bytes : List UInt8) : Term :=
  .bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)

def get (key : String) (term : Term) : Except Exception Term :=
  Erlang.erlang.«map_get/2» (.atom key) term

def observe (child : Term) : Except Exception Term := do
  let count ← get "count" child
  let samples ← get "samples" child
  pure (.tuple #[count, samples])

def selected (record : Term) : Except Exception Term := do
  match ← get "choice" record with
  | .tuple ⟨[.atom "selected", child]⟩ => observe child
  | _ => .error .exhausted

def expected (count : Int) (samples : List Int) : Term :=
  .tuple #[.integer count, samples.foldr (fun n xs => .cons (.integer n) xs) .nil]

def first (tag : UInt8) := [tag, 10, 13, 7, 0, 0, 0, 21, 1, 0, 0, 0]
def second (tag : UInt8) := [tag, 10, 13, 0, 0, 0, 0, 21, 2, 0, 0, 0]
def third (tag : UInt8) := [tag, 5, 21, 3, 0, 0, 0]

set_option maxHeartbeats 8000000
set_option cbv.maxSteps 2000000
set_option maxRecDepth 8192

theorem singular_merge :
    (Elixir.FragmentAudit.Record.«decode!/1» (wire (first 10 ++ second 10 ++ third 10)) >>= get "item" >>= observe) =
      .ok (expected 0 [1, 2, 3]) := by
  cbv

theorem optional_merge :
    (Elixir.FragmentAudit.Record.«decode!/1» (wire (first 18 ++ third 18)) >>= get "optional_item" >>= observe) =
      .ok (expected 7 [1, 3]) := by
  cbv

theorem oneof_merge :
    (Elixir.FragmentAudit.Record.«decode!/1» (wire (first 26 ++ second 26)) >>= selected) =
      .ok (expected 0 [1, 2]) := by
  cbv

theorem oneof_switch :
    (Elixir.FragmentAudit.Record.«decode!/1» (wire (first 26 ++ [32, 1] ++ third 26)) >>= selected) =
      .ok (expected 0 [3]) := by
  cbv

open Lean Elab Command in
run_cmd do
  for law in [``singular_merge, ``optional_merge, ``oneof_merge, ``oneof_switch] do
    for axiomName in ← collectAxioms law do
      unless axiomName ∈ [``propext, ``Quot.sound, ``Classical.choice] do
        throwError "{law} depends on {axiomName}"

end FragmentLaws
