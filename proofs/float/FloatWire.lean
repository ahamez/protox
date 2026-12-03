module

public import Elixir.Protox.Decode

@[expose] public section

set_option maxRecDepth 8192
set_option maxHeartbeats 4000000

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

def binary (bytes : List UInt8) : Term :=
  .bitstring ⟨bytes.toArray⟩ 0 (valid_aligned _)

-- Positive and negative quiet and signaling NaNs have the same Protox value.
example : Kind.scalar .single (binary [0, 0, 128, 127]) =
    .ok (.tuple #[.atom "infinity", binary []]) := by rfl

example : Kind.scalar .single (binary [0, 0, 128, 255]) =
    .ok (.tuple #[.atom "-infinity", binary []]) := by rfl

example : Kind.scalar .single (binary [1, 0, 128, 127]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .single (binary [0, 0, 192, 127]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .single (binary [1, 0, 128, 255]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .single (binary [0, 0, 192, 255]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

theorem float_special_order (acc : Term) :
    «parse_repeated_float/2» acc (binary [0, 0, 128, 127, 0, 0, 128, 255, 1, 0, 128, 127, 0, 0, 192, 255]) =
      .ok (.cons (.atom "nan") (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)))) := by
  rw [«parse_repeated_float/2».eq_def]
  change «parse_repeated_float/2» (.cons (.atom "infinity") acc) (binary [0, 0, 128, 255, 1, 0, 128, 127, 0, 0, 192, 255]) = _
  rw [«parse_repeated_float/2».eq_def]
  change «parse_repeated_float/2» (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)) (binary [1, 0, 128, 127, 0, 0, 192, 255]) = _
  rw [«parse_repeated_float/2».eq_def]
  change «parse_repeated_float/2» (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc))) (binary [0, 0, 192, 255]) = _
  rw [«parse_repeated_float/2».eq_def]
  change «parse_repeated_float/2» (.cons (.atom "nan") (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)))) (binary []) = _
  rw [«parse_repeated_float/2».eq_def]
  rfl

example : Kind.scalar .double (binary [0, 0, 0, 0, 0, 0, 240, 127]) =
    .ok (.tuple #[.atom "infinity", binary []]) := by rfl

example : Kind.scalar .double (binary [0, 0, 0, 0, 0, 0, 240, 255]) =
    .ok (.tuple #[.atom "-infinity", binary []]) := by rfl

example : Kind.scalar .double (binary [1, 0, 0, 0, 0, 0, 240, 127]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .double (binary [0, 0, 0, 0, 0, 0, 248, 127]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .double (binary [1, 0, 0, 0, 0, 0, 240, 255]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

example : Kind.scalar .double (binary [0, 0, 0, 0, 0, 0, 248, 255]) =
    .ok (.tuple #[.atom "nan", binary []]) := by rfl

theorem double_special_order (acc : Term) :
    «parse_repeated_double/2» acc (binary [0, 0, 0, 0, 0, 0, 240, 127, 0, 0, 0, 0, 0, 0, 240, 255, 1, 0, 0, 0, 0, 0, 240, 127, 0, 0, 0, 0, 0, 0, 248, 255]) =
      .ok (.cons (.atom "nan") (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)))) := by
  rw [«parse_repeated_double/2».eq_def]
  change «parse_repeated_double/2» (.cons (.atom "infinity") acc) (binary [0, 0, 0, 0, 0, 0, 240, 255, 1, 0, 0, 0, 0, 0, 240, 127, 0, 0, 0, 0, 0, 0, 248, 255]) = _
  rw [«parse_repeated_double/2».eq_def]
  change «parse_repeated_double/2» (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)) (binary [1, 0, 0, 0, 0, 0, 240, 127, 0, 0, 0, 0, 0, 0, 248, 255]) = _
  rw [«parse_repeated_double/2».eq_def]
  change «parse_repeated_double/2» (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc))) (binary [0, 0, 0, 0, 0, 0, 248, 255]) = _
  rw [«parse_repeated_double/2».eq_def]
  change «parse_repeated_double/2» (.cons (.atom "nan") (.cons (.atom "nan") (.cons (.atom "-infinity") (.cons (.atom "infinity") acc)))) (binary []) = _
  rw [«parse_repeated_double/2».eq_def]
  rfl

end PackedFloat
