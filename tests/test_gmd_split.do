* Tests for the parts of gmd that depend on files a release may or may not
* ship: the split downloads (by country / by variable), labelled raw .dta
* files, and labels in vars(list). Run from the repository root:
*   stata-mp -b do tests/test_gmd_split.do   (log: test_gmd_split.log)
* A local folder stands in for the data server (global GMD_ROOT), so the suite
* needs no internet access. It is built from tests/_scratch/data/GMD_2025_09.dta
* (run tests/test_gmd.do first) with split/split_gmd.do, the script the release
* pipeline uses as its reference.
*
* The fake server holds three "releases" of the same data:
*   2026_09  raw files only (CSV and .dta): raw data must still come from the CSV
*   2026_12  full file only, plus one variable file in an unknown layout
*   2027_01  full file (stamped and signed), split files, raw files
clear all
set more off
set linesize 120

local root : pwd
adopath ++ "`root'/stata"
local scratch "`root'/tests/_scratch"
confirm file "`scratch'/data/GMD_2025_09.dta"

program define check
    args cond msg
    if `cond' di as text "PASS: `msg'"
    else {
        di as err "FAIL: `msg'"
        global fails = $fails + 1
    }
end
global fails 0

* Run a command and report whether its output contains a text:
*   outhas "text" : command
program define outhas, rclass
    gettoken needle 0 : 0
    gettoken colon 0 : 0, parse(":")
    local ls = c(linesize)
    tempfile out
    set linesize 255
    cap log close outhas
    qui log using `"`out'"', text replace name(outhas)
    cap noi `0'
    local rc = _rc
    qui log close outhas
    set linesize `ls'
    mata: st_local("found", strofreal(sum(strpos(cat(st_local("out")), st_local("needle")) :> 0) > 0))
    return scalar found = `found'
    return scalar rc = `rc'
end

* Compare the data in memory with a saved result: same rows, same values,
* same variables in the same order
program define samedata, rclass
    args file
    qui ds
    local here `r(varlist)'
    local n = _N
    qui describe using `"`file'"', varlist
    local same = ("`here'" == "`r(varlist)'" & `n' == r(N))
    if `same' {
        cap cf _all using `"`file'"'
        if _rc != 0 local same = 0
    }
    return scalar same = `same'
end

* ---- build the fake server ----
local server "`scratch'/server"
foreach d in "" "/helpers" "/distribute" "/distribute/2026_12" "/distribute/2026_12/by_variable" "/distribute/2027_01" {
    cap mkdir "`server'`d'"
}
cap mkdir "`scratch'/server_nolabel"
cap mkdir "`scratch'/server_nolabel/helpers"
cap mkdir "`scratch'/split_personal"
cap mkdir "`scratch'/split_cwd"
cap mkdir "`scratch'/split_saved"
sysdir set PERSONAL "`scratch'/split_personal"
cap erase "`scratch'/split_personal/gmd_datadir.txt"
foreach d in split_cwd split_saved {
    local old : dir "`scratch'/`d'" files "*.dta"
    foreach f of local old {
        erase "`scratch'/`d'/`f'"
    }
}

* versions
tempname fh
file open `fh' using "`server'/helpers/versions.csv", write replace text
file write `fh' "versions,version_package" _n "2026_09,2.1.0" _n "2026_12,2.1.0" _n "2027_01,2.1.0" _n
file close `fh'
copy "`server'/helpers/versions.csv" "`scratch'/server_nolabel/helpers/versions.csv", replace

* full files: 2026_12 stamped, 2027_01 stamped and signed
use "`scratch'/data/GMD_2025_09.dta", clear
cap datasignature clear
char _dta[gmd_version] "2026_12"
qui save "`server'/distribute/GMD_2026_12.dta", replace
char _dta[gmd_version] "2027_01"
qui datasignature set, reset
qui save "`server'/distribute/GMD_2027_01.dta", replace
qui count
local N_full = r(N)

* country list
preserve
keep ISO3 countryname
qui duplicates drop
qui save "`server'/helpers/countrylist.dta", replace
restore

* variable list, with and without the label column
qui ds ISO3 countryname id year, not
local datavars `r(varlist)'
tempname pv
tempfile vl
postfile `pv' str32 variables str20 units str80 definition str80 label using `vl'
foreach v of local datavars {
    post `pv' ("`v'") ("unit of `v'") ("Long definition of `v'") ("Short label of `v'")
}
postclose `pv'
use `vl', clear
export delimited using "`server'/helpers/varlist.csv", replace
drop label
export delimited using "`scratch'/server_nolabel/helpers/varlist.csv", replace
clear

* split files of 2027_01, built by the reference script
do "`root'/split/split_gmd.do" "`server'/distribute/GMD_2027_01.dta" "`server'/distribute/2027_01"
clear

* 2026_12: one variable file in a layout gmd does not know (no layout mark)
use ISO3 year nGDP in 1/50 using "`server'/distribute/GMD_2026_12.dta", clear
qui save "`server'/distribute/2026_12/by_variable/nGDP.dta", replace

* raw files: labelled .dta and unlabelled CSV for nGDP; CSV only for pop
clear
input str3 ISO3 str10 countryname int year double(nGDP SRC1)
"CUW" "Curaçao" 2000 1 1
"CUW" "Curaçao" 2001 2 2
"USA" "States" 2000 3 3
end
foreach v in 2026_09 2027_01 {
    export delimited using "`server'/distribute/nGDP_`v'.csv", replace
}
export delimited using "`server'/distribute/pop_2027_01.csv", replace
label variable nGDP "Raw label of nGDP"
label variable SRC1 "Raw label of SRC1"
foreach v in 2026_09 2027_01 {
    qui save "`server'/distribute/nGDP_`v'.dta", replace
}
clear

global GMD_ROOT "`server'"
cd "`scratch'/split_cwd"

* ---- split downloads give what the full file gives ----
* Each call runs twice: on 2027_01, which has split files, and on 2026_12,
* which has the same data in the full file only.
di _n "=== split downloads match the full file"
local i = 0
foreach call in "nGDP" "ngdp POP" "nGDP pop CPI, country(USA FRA)" "rGDP, country(USA) years(1990/2000)" ///
    "M3, country(usa, fra gbr)" ", country(USA)" ", country(usa, fra gbr)" ", country(FRA) years(2000/2010)" {
    local ++i
    local comma = cond(strpos(`"`call'"', ","), "", ",")
    local kind = cond(substr(trim(`"`call'"'), 1, 1) == ",", "by_country", "by_variable")
    cap noi gmd `call' `comma' version(2026_12)
    local ok_full = (_rc == 0 & "`r(subset)'" == "" & _N > 0)
    tempfile full`i'
    qui save `full`i''
    cap noi gmd `call' `comma' version(2027_01)
    local ok_split = (_rc == 0 & "`r(subset)'" == "`kind'" & "`r(origin)'" == "download")
    samedata `full`i''
    check `=`ok_full' & `ok_split' & r(same)==1' `"gmd `call': `kind' files give the full-file result"'
}

di _n "=== results of a split download"
gmd nGDP pop, version(2027_01)
check `="`r(version)'"=="2027_01" & r(verified)==0 & "`r(datasignature)'"==""' "split download reports the version and no signature"
check `="`: data label'"=="Global Macro Database, version 2027_01"' "split download carries the version label"
check `="`: char _dta[datasignature_si]'"==""' "split download carries no signature of the full release"
check `=c(changed)==0' "split download is not flagged as changed"
gmd, version(2027_01)
check `=_N==`N_full' & "`r(subset)'"=="" & r(verified)==1' "a call without filters still reads the signed full file"

* ---- cases that must read the full file ----
di _n "=== fallbacks to the full file"
cap noi gmd *GDP, version(2027_01)
check `=_rc==0 & "`r(subset)'"=="" & _N>0' "a wildcard reads the full file"
cap noi gmd nGDP, version(2026_12)
check `=_rc==0 & "`r(subset)'"=="" & _N>50' "a variable file in an unknown layout is ignored"
cap noi gmd, version(2026_12) country(USA)
check `=_rc==0 & "`r(subset)'"=="" & _N>0' "a release without country files reads the full file"
use "`server'/distribute/GMD_2027_01.dta", clear
qui levelsof ISO3 in 1/`=_N', local(isos)
local many ""
forvalues k = 1/30 {
    local many "`many' `: word `k' of `isos''"
}
clear
cap noi gmd, version(2027_01) country(`many')
qui levelsof ISO3, local(got)
check `=_rc==0 & "`r(subset)'"=="" & `: word count `got''==30' "thirty countries read the full file"
cap noi gmd banana, version(2027_01)
check `=_rc==498' "an unknown variable is still rejected"
cap noi gmd nGDP, version(2027_01) country(ZZZ)
check `=_rc==498' "an unknown country is still rejected"
sysuse auto, clear
cap noi gmd nGDP, version(2027_01) country(ZZZ) clear
cap confirm variable mpg
check `=_rc==0' "a rejected call leaves the data in memory"

* ---- raw data ----
di _n "=== raw data: labelled .dta from releases after 2026_09"
gmd nGDP, raw version(2027_01) clear
check `="`: variable label SRC1'"=="Raw label of SRC1"' "raw data of a later release come labelled from the .dta"
gmd nGDP, raw version(2026_09)
check `="`: variable label SRC1'"=="" & _N==3' "raw data up to 2026_09 come from the CSV"
check `=ustrlen(countryname[1])==7' "raw CSV is read as UTF-8"
gmd pop, raw version(2027_01)
check `=_N==3 & "`r(version)'"=="2027_01"' "raw data fall back to the CSV when there is no .dta"
cap noi gmd banana, raw version(2027_01)
check `=_rc==498' "raw data of an unknown variable rejected"

* ---- vars(list) ----
di _n "=== vars(list): labels when the server list has them"
outhas "Short label of nGDP" : gmd, vars(list)
check `=r(found)==1 & r(rc)==0' "vars(list) prints the labels"
outhas "Long definition of nGDP" : gmd, vars(list)
check `=r(found)==0' "vars(list) leaves the long definitions out"
outhas "Label" : gmd, vars(list)
check `=r(found)==1' "vars(list) heads the column Label"
global GMD_ROOT "`scratch'/server_nolabel"
outhas "Long definition of nGDP" : gmd, vars(list)
check `=r(found)==1 & r(rc)==0' "vars(list) prints definitions when the list has no labels"
global GMD_ROOT "`server'"
gmd, vars(load) clear
cap confirm variable definition
check `=_rc==0 & _N>0' "vars(load) still loads the full list"
clear

* ---- a saved copy wins over the split files ----
di _n "=== local copy first"
gmd, version(2027_01) save("`scratch'/split_saved")
gmd nGDP, version(2027_01) country(USA)
check `="`r(origin)'"=="local" & "`r(subset)'"==""' "a saved copy is used before the split files"

global GMD_ROOT ""
cap erase "`scratch'/split_personal/gmd_datadir.txt"
cd "`root'"

di _n "=== SUMMARY: $fails failures"
if $fails > 0 exit 1
