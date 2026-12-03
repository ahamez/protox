module

public import FloatWire

@[expose] public section

namespace PackedFloat
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

def payload {k : Kind} : List (Field k) → List Bool
  | [] => []
  | w :: ws => put w (payload ws)

def accumulate {k : Kind} (acc : Term) (ws : List (Field k)) :=
  ws.foldl (fun tail w => .cons w.value tail) acc

private theorem aligned {k : Kind} (ws : List (Field k)) : (payload ws).length % 8 = 0 := by
  induction ws with
  | nil => rfl
  | cons w ws ih =>
    simp only [payload, put, List.length_append, w.bits_length]
    cases k <;> simp_all [Kind.width, Nat.add_mod]

private theorem tailOK {k : Kind} (ws : List (Field k)) :
    matchTail (ofBits (payload ws)) (.atom "all") 8 = true := by
  simp only [matchTail, ofBits, pack_bitSize]
  simp [aligned]

private theorem nonempty {k : Kind} (w : Field k) (tail : List Bool) :
    matchEnd (ofBits (put w tail)) = false := by
  have pos : 0 < k.width := by cases k <;> decide
  simp [matchEnd_bits, put, w.bits_length] <;> omega

private theorem readEmpty (k : Kind) : matchFloat (ofBits []) k.width true = none := by cases k <;> rfl

private theorem read (k : Kind) (w : Field k) (tail : List Bool) :
    matchFloat (ofBits (put w tail)) k.width true =
      if w.float.isSome then some (w.value, ofBits tail) else none := by
  rw [readFloat]
  cases h : w.float with
  | none => rfl
  | some v => rw [finite_value k w v h]; rfl

macro "unfold_packed_lhs" : tactic => `(tactic|
  conv => lhs; first | rw [«parse_repeated_float/2».eq_def] | rw [«parse_repeated_double/2».eq_def])

private theorem one (k : Kind) (w : Field k) (rest : List (Field k)) (acc : Term)
    (short : rest.length < 3) :
    k.packed acc (ofBits (put w (payload rest))) =
      k.packed (.cons w.value acc) (ofBits (payload rest)) := by
  have scalar := scalar_step k w (payload rest) (aligned rest)
  have rd := read k
  have stop := readEmpty k
  match rest with
  | [] | [_] | [_, _] => _
  | _ :: _ :: _ :: _ => simp at short; omega
  all_goals
    simp only [payload] at scalar ⊢
    cases k <;> simp only [Kind.packed, Kind.width, Kind.scalar] at rd stop scalar ⊢
    all_goals
      unfold_packed_lhs
      simp only [nonempty, rd, scalar, bind, Except.bind]
      repeat' first | (split <;> simp only [extract_some, extract_none, rd, stop])

-- A special value anywhere in the four-word lookahead sends the first word
-- through the scalar clause. The next iteration retries with the remaining words.
private theorem block (k : Kind) (a b c d : Field k) (ws : List (Field k)) (acc : Term) :
    k.packed acc (ofBits (put a (put b (put c (put d (payload ws)))))) =
      if a.float.isSome && b.float.isSome && c.float.isSome && d.float.isSome then
        k.packed (.cons d.value (.cons c.value (.cons b.value (.cons a.value acc)))) (ofBits (payload ws))
      else k.packed (.cons a.value acc) (ofBits (put b (put c (put d (payload ws))))) := by
  have rd := read k
  have ht := tailOK ws
  have scalar := scalar_step k a (payload (b :: c :: d :: ws)) (aligned _)
  simp only [payload] at scalar
  cases k <;> simp only [Kind.packed, Kind.width, Kind.scalar] at rd scalar ⊢
  all_goals
    unfold_packed_lhs
    cases ha : a.float.isSome <;> cases hb : b.float.isSome <;>
      cases hc : c.float.isSome <;> cases hd : d.float.isSome <;>
      simp only [rd, nonempty, scalar, ha, hb, hc, hd, ht, Bool.and_self, Bool.and_false,
        Bool.and_true, Bool.false_eq_true, ite_true, ite_false,
        extract_some, extract_none, bind, Except.bind]

-- The packed API prepends each decoded element, leaving the starting accumulator as the tail.
theorem packed_values (k : Kind) (ws : List (Field k)) (acc : Term) :
    k.packed acc (ofBits (payload ws)) = .ok (accumulate acc ws) := by
  match ws with
  | [] => exact empty k acc
  | [a] | [a, _] | [a, _, _] =>
    rw [payload, one k _ _ _ (by simp)]
    exact packed_values k _ _
  | a :: b :: c :: d :: rest =>
    simp only [payload, block]
    split
    · exact packed_values k rest _
    · exact packed_values k (b :: c :: d :: rest) _
termination_by ws.length

def scalarLoop (k : Kind) : Nat → Term → Term → Except Exception Term
  | 0, acc, _ => .ok acc
  | n+1, acc, bytes => do
    match ← k.scalar bytes with
    | .tuple ⟨[v, rest]⟩ => scalarLoop k n (.cons v acc) rest
    | _ => .error .exhausted

theorem scalar_values (k : Kind) (ws : List (Field k)) (acc : Term) :
    scalarLoop k ws.length acc (ofBits (payload ws)) = .ok (accumulate acc ws) := by
  induction ws generalizing acc with
  | nil => rfl
  | cons w ws ih =>
    simp only [List.length_cons, payload, scalarLoop, scalar_step k w _ (aligned ws), bind, Except.bind]
    exact ih _

private theorem field_of_bits (k : Kind) (bits : List Bool) (len : bits.length = k.width) :
    ∃ w : Field k, w.bits = bits := by
  obtain ⟨bs, rfl⟩ := split_bytes bits (by rw [len]; cases k <;> decide)
  rw [wire_length] at len
  have count : bs.length = k.lowBytes+2 := by cases k <;> simp [Kind.lowBytes, Kind.width] at * <;> omega
  have size : (bs.take k.lowBytes).length = k.lowBytes := by simp [count]
  have remaining : (bs.drop k.lowBytes).length = 2 := by simp [count]
  have eq := List.take_append_drop k.lowBytes bs
  match h : bs.drop k.lowBytes with
  | [p, q] =>
    refine ⟨⟨bs.take k.lowBytes, size, p, q⟩, ?_⟩
    rw [h] at eq
    exact congrArg wire eq
  | [] | [_] | _ :: _ :: _ :: _ => simp [h] at remaining

private theorem split_fields (k : Kind) (bits : List Bool) (whole : bits.length % k.width = 0) :
    ∃ ws : List (Field k), payload ws = bits ∧ ws.length = bits.length / k.width := by
  by_cases nil : bits = []
  · subst bits
    exact ⟨[], rfl, by simp⟩
  have pos := List.length_pos_iff.mpr nil
  have enough : k.width ≤ bits.length := by cases k <;> simp [Kind.width] at * <;> omega
  have rem : (bits.drop k.width).length % k.width = 0 := by
    cases k <;> simp [Kind.width] at * <;> omega
  obtain ⟨tail, ht, hn⟩ := split_fields k (bits.drop k.width) rem
  obtain ⟨first, hf⟩ := field_of_bits k (bits.take k.width) (by simp [Nat.min_eq_left enough])
  refine ⟨first :: tail, ?_, ?_⟩
  · simp [payload, put, hf, ht]
  · rw [List.length_cons, hn, List.length_drop]
    cases k <;> simp [Kind.width] at * <;> omega
termination_by bits.length
decreasing_by simp only [List.length_drop]; cases k <;> simp [Kind.width] at * <;> omega

theorem packed_agrees_with_scalar (k : Kind) (bits : List Bool)
    (whole : bits.length % k.width = 0) (acc : Term) :
    k.packed acc (ofBits bits) = scalarLoop k (bits.length / k.width) acc (ofBits bits) := by
  obtain ⟨ws, rfl, hn⟩ := split_fields k bits whole
  rw [← hn, packed_values, scalar_values]

end PackedFloat
