module

public import Elixir.Protox.Decode

@[expose] public section

namespace Fixed
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

inductive Kind where | fixed32 | fixed64 | sfixed32 | sfixed64

def Kind.width : Kind → Nat
  | .fixed32 | .sfixed32 => 32
  | .fixed64 | .sfixed64 => 64

def Kind.signed : Kind → Bool
  | .sfixed32 | .sfixed64 => true
  | _ => false

def Kind.scalar : Kind → Term → Except Exception Term
  | .fixed32 => «parse_fixed32/1»
  | .fixed64 => «parse_fixed64/1»
  | .sfixed32 => «parse_sfixed32/1»
  | .sfixed64 => «parse_sfixed64/1»

def Kind.packed : Kind → Term → Term → Except Exception Term
  | .fixed32 => «parse_repeated_fixed32/2»
  | .fixed64 => «parse_repeated_fixed64/2»
  | .sfixed32 => «parse_repeated_sfixed32/2»
  | .sfixed64 => «parse_repeated_sfixed64/2»

abbrev Field (k : Kind) := { bits : List Bool // bits.length = k.width }

def put {k : Kind} (w : Field k) (tail : List Bool) := w.val ++ tail

def payload {k : Kind} : List (Field k) → List Bool
  | [] => []
  | w :: ws => put w (payload ws)

-- Interpret the wire bits as little-endian, with two's-complement sign extension.
def value {k : Kind} (w : Field k) : Term :=
  let n := decodeInteger w.val true
  .integer (if k.signed && n ≥ 2^(k.width-1) then (n : Int) - 2^k.width else (n : Int))

private theorem readField (k : Kind) (w : Field k) (tail : List Bool) :
    matchInteger (ofBits (put w tail)) (.integer k.width) 1 k.signed true =
      some (value w, ofBits tail) := by
  obtain ⟨bits, h⟩ := w
  have pos : 0 < k.width := by cases k <;> decide
  simp only [put, matchInteger, ofBits, pack_toBits, value]
  simp [← h, pos, List.length_append, show 0 < bits.length by omega]

private theorem aligned {k : Kind} (ws : List (Field k)) : (payload ws).length % 8 = 0 := by
  induction ws with
  | nil => rfl
  | cons w ws ih =>
    simp only [payload, put, List.length_append, w.property]
    cases k <;> simp_all [Kind.width, Nat.add_mod]

private theorem tailOK {k : Kind} (ws : List (Field k)) :
    matchTail (ofBits (payload ws)) (.atom "all") 8 = true := by
  simp only [matchTail, ofBits, pack_bitSize]
  simp [aligned]

private theorem nonempty {k : Kind} (w : Field k) (tail : List Bool) :
    matchEnd (ofBits (put w tail)) = false := by
  have pos : 0 < k.width := by cases k <;> decide
  simp [matchEnd_bits, put, w.property] <;> omega

private theorem readEmpty (k : Kind) :
    matchInteger (ofBits []) (.integer k.width) 1 k.signed true = none := by cases k <;> rfl

theorem scalar_step (k : Kind) (w : Field k) (ws : List (Field k)) :
    k.scalar (ofBits (put w (payload ws))) = .ok (.tuple #[value w, ofBits (payload ws)]) := by
  have field := readField k w (payload ws)
  cases k <;> simp only [Kind.width, Kind.signed] at field <;>
    simp [Kind.scalar, «parse_fixed32/1», «parse_fixed64/1», «parse_sfixed32/1», «parse_sfixed64/1»,
      field, tailOK]

-- A left fold that prepends each wire value gives reverse wire order followed by acc.
def accumulate {k : Kind} (acc : Term) (ws : List (Field k)) :=
  ws.foldl (fun tail w => .cons (value w) tail) acc

-- Only complete blocks of four take the unrolled clause. The final zero to
-- three fields take the same one-field clause until the payload is empty.
private theorem empty (k : Kind) (acc : Term) :
    k.packed acc (ofBits []) = .ok acc := by
  cases k <;> simp only [Kind.packed]
  all_goals first
    | rw [«parse_repeated_fixed32/2».eq_def]; rfl
    | rw [«parse_repeated_fixed64/2».eq_def]; rfl
    | rw [«parse_repeated_sfixed32/2».eq_def]; rfl
    | rw [«parse_repeated_sfixed64/2».eq_def]; rfl

macro "unfold_packed_lhs" : tactic => `(tactic|
  conv => lhs; first
    | rw [«parse_repeated_fixed32/2».eq_def]
    | rw [«parse_repeated_fixed64/2».eq_def]
    | rw [«parse_repeated_sfixed32/2».eq_def]
    | rw [«parse_repeated_sfixed64/2».eq_def])

private theorem one (k : Kind) (w : Field k) (ws : List (Field k)) (acc : Term)
    (short : ws.length < 3) :
    k.packed acc (ofBits (put w (payload ws))) =
      k.packed (.cons (value w) acc) (ofBits (payload ws)) := by
  have ht := tailOK ws
  have rd := readField k
  have stop := readEmpty k
  match ws with
  | [] | [_] | [_, _] => _
  | _ :: _ :: _ :: _ => simp at short
  all_goals
    simp only [payload] at ht ⊢
    cases k <;> simp only [Kind.packed, Kind.width, Kind.signed] at rd stop ⊢
    all_goals
      unfold_packed_lhs
      simp only [nonempty, rd, stop, extract_some, extract_none, ht]

private theorem four (k : Kind) (a b c d : Field k) (ws : List (Field k)) (acc : Term) :
    k.packed acc (ofBits (put a (put b (put c (put d (payload ws)))))) =
      k.packed (.cons (value d) (.cons (value c) (.cons (value b) (.cons (value a) acc))))
        (ofBits (payload ws)) := by
  have rd := readField k
  have ht := tailOK ws
  cases k <;> simp only [Kind.packed, Kind.width, Kind.signed] at rd ⊢
  all_goals
    unfold_packed_lhs
    simp only [nonempty, rd, extract_some, ht]

theorem packed_values (k : Kind) (ws : List (Field k)) (acc : Term) :
    k.packed acc (ofBits (payload ws)) = .ok (accumulate acc ws) := by
  match ws with
  | [] => exact empty k acc
  | [a] | [a, _] | [a, _, _] =>
    rw [payload, one k _ _ _ (by simp)]
    exact packed_values k _ _
  | a :: b :: c :: d :: rest =>
    simp only [payload, four]
    exact packed_values k rest _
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
    simp only [List.length_cons, payload, scalarLoop, scalar_step, bind, Except.bind]
    exact ih _

theorem packed_agrees_with_scalar (k : Kind) (ws : List (Field k)) (acc : Term) :
    k.packed acc (ofBits (payload ws)) = scalarLoop k ws.length acc (ofBits (payload ws)) := by
  rw [packed_values, scalar_values]

end Fixed
