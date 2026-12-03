module

public import Elixir.Protox.Decode

@[expose] public section

namespace PackedFloat
open Lynx Lynx.Term.Bitstring Elixir.Protox.Decode

inductive Kind where | single | double

def Kind.width : Kind → Nat | .single => 32 | .double => 64
def Kind.scalar : Kind → Term → Except Exception Term
  | .single => «parse_float/1»
  | .double => «parse_double/1»

def Kind.packed : Kind → Term → Term → Except Exception Term
  | .single => «parse_repeated_float/2»
  | .double => «parse_repeated_double/2»

theorem empty (k : Kind) (acc : Term) : k.packed acc (ofBits []) = .ok acc := by
  cases k <;> simp only [Kind.packed]
  · rw [«parse_repeated_float/2».eq_def]; rfl
  · rw [«parse_repeated_double/2».eq_def]; rfl

end PackedFloat
