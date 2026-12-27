module

public import Elixir.FragmentAudit.Item
import Lean

open Lynx

namespace FragmentFinalizer

def state (count a b : Term) : Term :=
  .map [(.atom "count", count), (.atom "samples", .cons b (.cons a .nil)),
    (.atom "__uf__", .nil), (.atom "__struct__", .atom "Elixir.FragmentAudit.Item")]

theorem finalizer_reverses (count a b : Term) :
    (Elixir.FragmentAudit.Item.«__finish_decode__/1» (state count a b) >>=
      Erlang.erlang.«map_get/2» (.atom "samples")) = .ok (.cons a (.cons b .nil)) := by
  cbv

theorem finalizer_preserves_count (count a b : Term) :
    (Elixir.FragmentAudit.Item.«__finish_decode__/1» (state count a b) >>=
      Erlang.erlang.«map_get/2» (.atom "count")) = .ok count := by
  cbv

end FragmentFinalizer
