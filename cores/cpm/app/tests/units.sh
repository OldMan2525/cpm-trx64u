# shellcheck shell=bash
# The units of cpm (the layout of cores/zxnext/app/tests/units.sh). tests/coreapp/run.sh sources this file at its end, with every variable and function of the shared harness set; the test programs, sources and headers of this folder win over the shared ones for this app (CORE_TESTS, find_src, tpath).
TESTS_CPM="$ROOT/cores/cpm/app/tests"
own_drv_dir cpm "$T/cpmtab" || { echo "coreapp: CP/M Plus' driver table was not generated" >&2; exit 1; }   # cpm_regs.h names the registers through it
CPMLIB="$ROOT/cores/cpm/app/lib"
# CP/M Plus is its own app (cores/cpm/app). cpmapp CMD... builds like zxnextapp, with the core's library, its table and TEST_APP_CPM: its units are in the group cpm.
INC_CPM=(-DTEST_APP_CPM=1 -I"$TESTS_CPM" -DGOLDEN_DIR=\"$TESTS_CPM/golden\" -I"$CPMLIB" -I"$T/cpmtab/drv")
for i in "${INC[@]}"; do case "$i" in "-I$T/drv"|-DGOLDEN_DIR=*) ;; *) INC_CPM+=("$i") ;; esac; done
cpmapp() { local INC=("${INC_CPM[@]}") CORE_TESTS="$TESTS_CPM" CA_APP=cpm APPLIB="$CPMLIB"; "$@"; }
CPMS="cpm.cc $BASEL"
cpmapp run cpm test_cpm.cc $CPMS
# the units its TOML B (cores/cpm/app/sdk.toml) names for the steps 8 and 9 of its lane. The sources are the app's own: cpm.cc and the base's (no other core). CP/M Plus has no ROM: no romreq unit.
CPMD="desc_check.cc overlay.cc descrec.cc cpm.cc $BASEL"
CPMM="menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc libfiles.cc"
RARGS="$T/bundles/desc_own.bin" cpmapp run cpm_desc test_desc.cc $CPMD
cpmapp run cpm_hotkeys test_hotkeys.cc $CPMD
cpmapp run cpm_keywalk test_keywalk.cc $CPMM instfiles.cc instcore.cc $CPMD
cpmapp run cpm_uicover test_uicover.cc uiapp.cc $CPMM $SVC $CPMD
RARGS="$BUN/app" cpmapp run cpm_descgen test_descgen.cc compiled_table.cc libfiles.cc libmenu.cc bundle.cc mediumwait.cc libload.cc screensvc.cc libscan.cc instfiles.cc instcore.cc start.cc handover.cc menuctl.cc picklist.cc filemgr.cc menukeytab.cc menuflows.cc menuvlist.cc lineedit.cc menutree.cc freeze.cc $CPMD
