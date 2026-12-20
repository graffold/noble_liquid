from formal_invariants import main


def test_formal_invariant_checker_passes() -> None:
    assert main() == 0
