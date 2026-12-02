"""Pass numeric top-level parameters from an NF test to simulation elaboration."""

import math
import os
from pathlib import Path
import re


def nftest_set_sim_parameters(**parameters):
    """Set simulation-top parameters before nftest_finish().

    For example, nftest_set_sim_parameters(DECRYPT=1, CORE_PERIOD=2.9).
    The simulation Tcl must provide NFTEST_SIM_PARAMETERS and read the file
    before launch_simulation. Values may be integers, booleans, or finite floats.
    Each call replaces the complete override list; unspecified parameters retain
    their HDL defaults. Parameters must be forwarded through the HDL hierarchy.
    """
    output = os.environ.get("NFTEST_SIM_PARAMETERS")
    if not output:
        raise RuntimeError("This simulation runner does not support Python parameter overrides")

    lines = []
    for name, value in parameters.items():
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_$]*", name):
            raise ValueError(f"Invalid HDL parameter name: {name!r}")
        if isinstance(value, bool):
            value = int(value)
        if not isinstance(value, (int, float)):
            raise TypeError(f"Parameter {name} must be an integer, boolean, or float")
        if isinstance(value, float) and not math.isfinite(value):
            raise ValueError(f"Parameter {name} must be finite")
        lines.append(f"{name}={value}\n")

    Path(output).write_text("".join(lines), encoding="ascii")
