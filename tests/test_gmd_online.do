* Smoke tests of the gmd package against the real data server. Run from the
* repository root:
*   stata-mp -b do tests/test_gmd_online.do   (log: test_gmd_online.log)
* Needs internet access. Every option is tested in detail, without the real
* server, by tests/test_gmd.do; this file only checks that the package and the
* files online fit together. It downloads the main dataset once, or only the
* split files when the most recent release has them.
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

* ---- lists and citations ----
cap noi gmd, version(list)
check `=_rc==0' "version(list)"
cap noi gmd, vars(list)
check `=_rc==0' "vars(list)"
cap noi gmd, country(list)
check `=_rc==0' "country(list)"
cap noi gmd, sources(list)
check `=_rc==0' "sources(list)"
cap noi gmd, cite(GMD)
check `=_rc==0' "cite(GMD)"
cap noi gmd, cite(IMF_WEO)
check `=_rc==0' "cite(IMF_WEO)"
cap noi gmd, print(GMD)
check `=_rc==0' "print(GMD)"

* ---- main dataset ----
cap noi gmd nGDP pop, country(usa, fra) years(2000/2001)
check `=_rc==0 & _N==4 & "`r(varlist)'"=="nGDP pop"' "main dataset: variables, countries and years"
check `="`: data label'"=="Global Macro Database, version `r(version)'" & "`r(version)'"!=""' "the data label states the version"
cap noi gmd nGDP, country(ZZZ)
check `=_rc==498' "invalid ISO3 code rejected"
cap noi gmd, country(WLF)
check `=_rc==0 & _N>0' "all variables for one country"

* ---- raw and source data ----
cap noi gmd ngdp, raw country(CUW)
check `=_rc==0 & _N>0 & ustrlen(countryname[1])==7' "raw data, with country names read as UTF-8"
cap noi gmd nGDP, sources(imf_weo) country(USA)
check `=_rc==0 & _N>0 & "`r(sources)'"=="IMF_WEO"' "source data with a variable and a country"
cap noi gmd, sources(ITA_10)
check `=_rc==0 & "`r(sources)'"=="CS10_ITA"' "country-specific source typed as its file name"
cap noi gmd infl, sources(BIS_CPI) country(USA)
check `=_rc==0 & "`r(varlist)'"=="BIS_infl"' "source whose variables use another prefix"

di _n "=== SUMMARY: $fails failures"
if $fails > 0 exit 1
