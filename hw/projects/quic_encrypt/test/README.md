# Python-controlled simulation parameters

Set top-level Verilog parameters in a test's `run.py` after `nftest_init()`:

```python
from NFTest import *

nftest_init(sim_loop=[], hw_config=[])
nftest_set_sim_parameters(DECRYPT=1)
nftest_start()
```

Use `DECRYPT=0` for encryption and `DECRYPT=1` for decryption. The simulation
harness forwards this parameter from `top_tb` through `top_sim` to `quic_encrypt`.
`CORE_PERIOD` is also a top-level parameter, in nanoseconds; for example:

```python
nftest_set_sim_parameters(DECRYPT=1, CORE_PERIOD=3.2)
```

Values may be integers, booleans, or finite floats. Call the helper once with
all overrides: a later call replaces the list. Any parameter not specified keeps
its HDL default (`DECRYPT=0`, `CORE_PERIOD=2.9`). To expose another IP parameter,
add it to the simulation top and forward it through the harness first.

The helper writes the file named by `NFTEST_SIM_PARAMETERS`, which the
`quic_encrypt` simulation Tcl sets to `test/sim_parameters.sim`. Tcl removes any
stale file before running the test, then applies the returned values before
`launch_simulation`. The file is ignored by Git and removed by `simclean`.

These are elaboration-time settings for the next simulation run. They do not
change parameters while simulation is running, regenerate catalog IP, or modify
the synthesis configuration. Other projects must add the same Tcl handoff before
using this helper.
