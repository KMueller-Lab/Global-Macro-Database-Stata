* Offline tests for the gmd package. Run from the repository root:
*   stata-mp -b do tests/test_gmd_offline.do   (log: test_gmd_offline.log)
* gmd keeps no local copy of the data, so without internet access it stops
* with a clear message. Internet access is switched off from inside Stata by
* pointing the HTTP proxy at a closed local port. Stata records proxy settings
* as permanent preferences, so the original values are saved first and always
* restored at the end; every command in between runs under capture so the
* do-file cannot stop before the reset.
clear all
set more off
set linesize 120

local root : pwd
adopath ++ "`root'/stata"
global GMD_ROOT ""

program define check
    args cond msg
    if `cond' di as text "PASS: `msg'"
    else {
        di as err "FAIL: `msg'"
        global fails = $fails + 1
    }
end
global fails 0

local old_proxy "`c(httpproxy)'"
local old_host  "`c(httpproxyhost)'"
local old_port  "`c(httpproxyport)'"
cap noi {
    set httpproxyhost "127.0.0.1"
    set httpproxyport 9
    set httpproxy on
}

sysuse auto, clear
cap noi gmd nGDP, country(USA) clear
check `=_rc==498' "without internet access gmd stops with an error"
cap confirm variable mpg
check `=_rc==0' "the data in memory are left as they were"
cap noi gmd, version(list)
check `=_rc==498' "version(list) needs internet access"
cap noi gmd, cite(GMD)
check `=_rc==498' "cite() needs internet access"
cap noi gmd, print(GMD)
check `=_rc==0' "print(GMD) still prints the citation, without a version"
cap noi gmd, print(Stata)
check `=_rc==0' "print(Stata) needs no internet access"

* ---- always restore the proxy settings ----
cap noi set httpproxy `old_proxy'
cap noi set httpproxyhost "`old_host'"
cap noi set httpproxyport `old_port'
query network

di _n "=== SUMMARY: $fails failures"
if $fails > 0 exit 1
