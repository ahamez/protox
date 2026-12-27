defmodule FragmentAudit do
  use Protox,
    namespace: __MODULE__,
    schema: """
    syntax = "proto3";
    message Item {
      fixed32 count = 1;
      repeated fixed32 samples = 2 [packed = false];
    }
    message Record {
      Item item = 1;
      optional Item optional_item = 2;
      oneof choice {
        Item selected = 3;
        bool cleared = 4;
      }
    }
    """
end
