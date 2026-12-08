#!/usr/bin/env python3
"""RETIRED at step 7. layer2_cpm.v was derived from cores/zx/layer2_zx.v with every output at idle (step 2 scaffold); it is now the wired top (cpm_machine, cpm_sd, cpm_regs,
cpm_pixw, cpm_swift + cpm_swift_cdc) and is edited by hand. Its check is tools/check_ports.py (the port list equals contract/layer2_ports.txt, every output is driven exactly once).
`--check` is kept so old command lines do not break: it says so and succeeds."""
import sys
print("gen_layer2: retired (layer2_cpm.v is maintained by hand; use tools/check_ports.py)")
sys.exit(0)
