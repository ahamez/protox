module

public import PackedDecode

@[expose] public section

namespace Packed
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

theorem payload_nil : payload [] = [] := rfl
theorem payload_cons (w : Word) (ws : List Word) : payload (w :: ws) = w.put (payload ws) := rfl

private theorem read_empty : matchInteger (ofBits []) (.integer 1) 1 false false = none := rfl

private theorem skip_zero {α : Type} (yes : Unit → α) (no : Term → α) :
    «parse_repeated_uint32/2».match_4 (fun _ => α) (.integer 1) yes no = no (.integer 1) := rfl

theorem clip_digit (size : Width) (d : Fin 128) : size.clip d.val = .integer d.val := by
  cases size <;> simp [Width.clip, Width.bits, Nat.mod_eq_of_lt (by omega : d.val < 4294967296),
    Nat.mod_eq_of_lt (by omega : d.val < 18446744073709551616)]

def threeShort : List Word → Bool
  | .last _ :: .last _ :: .last _ :: _ => true
  | _ => false

set_option maxRecDepth 8192
set_option maxHeartbeats 4000000

theorem single (size : Width) (a : Fin 128) (ws : List Word) (acc : Term)
    (h : threeShort ws = false) :
    size.packed acc (ofBits (byte false a (payload ws))) =
      size.packed (.cons (.integer a.val) acc) (ofBits (payload ws)) := by
  have ht := read_tail (payload ws) (aligned_payload ws)
  match ws with
  | [] | .more .. :: _ | [.last _] | .last _ :: .more .. :: _
    | [.last _, .last _] | .last _ :: .last _ :: .more .. :: _ => _
  | .last _ :: .last _ :: .last _ :: _ => contradiction
  all_goals
    simp only [payload_cons, payload_nil, Word.put] at ht ⊢
    cases size <;> simp only [Width.packed]
    all_goals
      conv => lhs; first | rw [«parse_repeated_uint32/2».eq_def] | rw [«parse_repeated_uint64/2».eq_def]
      simp only [nonempty_byte, read_flag, read_digit, read_empty, extract_none, ht,
        Bool.false_eq_true, ite_false, ite_true, extract_some, ↓skip_zero, truncate32,
        truncate64, clip_digit, bind, Except.bind]

def accumulate (size : Width) (acc : Term) (ws : List Word) :=
  ws.foldl (fun tail w => .cons (size.clip w.value) tail) acc

theorem packed_values (size : Width) (ws : List Word) (acc : Term) :
    size.packed acc (ofBits (payload ws)) = .ok (accumulate size acc ws) := by
  match ws with
  | [] => exact empty size acc
  | .more d w :: rest =>
    rw [payload_cons, long _ _ _ _ _ (aligned_payload rest)]
    exact packed_values size rest _
  | .last a :: rest =>
    by_cases h : threeShort rest = false
    · rw [payload_cons, Word.put, single _ _ _ _ h, ← clip_digit size a]
      exact packed_values size rest _
    · match rest with
      | .last b :: .last c :: .last d :: tail =>
        simp only [payload_cons, Word.put, four _ _ _ _ _ _ _ (aligned_payload tail)]
        simpa [accumulate, Word.value, clip_digit] using
          packed_values size tail (.cons (.integer d.val) (.cons (.integer c.val)
            (.cons (.integer b.val) (.cons (.integer a.val) acc))))
      | [] | .more .. :: _ | [.last _] | .last _ :: .more .. :: _
        | [.last _, .last _] | .last _ :: .last _ :: .more .. :: _ => contradiction
termination_by ws.length

-- Iterate the actual scalar parser, threading its returned tail into the next call.
def scalarLoop (size : Width) : Nat → Term → Term → Except Exception Term
  | 0, acc, _ => .ok acc
  | n+1, acc, bytes => do
    match ← size.scalar bytes with
    | .tuple ⟨[v, rest]⟩ => scalarLoop size n (.cons v acc) rest
    | _ => .error .exhausted

theorem scalar_values (size : Width) (ws : List Word) (acc : Term) :
    scalarLoop size ws.length acc (ofBits (payload ws)) = .ok (accumulate size acc ws) := by
  induction ws generalizing acc with
  | nil => rfl
  | cons w ws ih =>
    simp only [List.length_cons, payload_cons, scalarLoop, scalar_step _ _ _ (aligned_payload ws),
      bind, Except.bind]
    exact ih _

theorem packed_agrees_with_scalar (size : Width) (ws : List Word) (acc : Term) :
    size.packed acc (ofBits (payload ws)) = scalarLoop size ws.length acc (ofBits (payload ws)) := by
  rw [packed_values, scalar_values]

end Packed
