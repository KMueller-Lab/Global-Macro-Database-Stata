* Tests for the gmd package. Run from the repository root:
*   stata-mp -b do tests/test_gmd.do   (log: test_gmd.log in the root)
* A local folder stands in for the data server (global GMD_ROOT), so every
* option can be tested without downloading from the real server. The folder is
* built from one real release, GMD_2025_09.dta, which is downloaded once into
* tests/_scratch/data, and from split/split_gmd.do, the script the release
* pipeline uses to build the split files.
*
* The stand-in server holds four "releases" of the same data:
*   2026_09  raw files only (CSV and .dta): raw data must come from the CSV
*   2026_10  full file without income groups
*   2026_12  full file, plus one variable file in an unknown layout
*   2027_01  full file, split files, raw files (the most recent version)
clear all
set more off
set linesize 120

local root : pwd
adopath ++ "`root'/stata"
local scratch "`root'/tests/_scratch"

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

* ==============================================================================
* BUILD THE STAND-IN SERVER
* ==============================================================================
local server "`scratch'/server"
foreach d in "" "/data" "/server" "/server/helpers" "/server/distribute" "/server/distribute/2026_12" ///
    "/server/distribute/2026_12/by_variable" "/server/distribute/2027_01" "/server/clean" "/server/clean/combined" ///
    "/server_nolabel" "/server_nolabel/helpers" {
    cap mkdir "`scratch'`d'"
}

* One real release, downloaded once
cap confirm file "`scratch'/data/GMD_2025_09.dta"
if _rc != 0 copy "https://gmd-releases.s3.ap-southeast-2.amazonaws.com/data/distribute/GMD_2025_09.dta" "`scratch'/data/GMD_2025_09.dta"

* Versions
tempname fh
file open `fh' using "`server'/helpers/versions.csv", write replace text
file write `fh' "versions,version_package" _n "2026_09,2.1.0" _n "2026_10,2.1.0" _n "2026_12,2.1.0" _n "2027_01,2.1.0" _n
file close `fh'
copy "`server'/helpers/versions.csv" "`scratch'/server_nolabel/helpers/versions.csv", replace

* Full files: 2026_10 as released (no income groups), the others with income groups
use "`scratch'/data/GMD_2025_09.dta", clear
cap datasignature clear
qui save "`server'/distribute/GMD_2026_10.dta", replace
gen income_group = cond(inlist(ISO3, "USA", "FRA", "GBR"), "High income", cond(ISO3 == "MWI", "Low income", "Lower middle income"))
label variable income_group "Income group"

* Forecast flags: one that is 0 wherever the value is not a forecast (also where
* France has no data), one that is 1 or missing
gen forecast_nGDP = (year >= 2024) if !missing(nGDP) | ISO3 == "FRA"
gen forecast_pop = 1 if year >= 2025 & !missing(pop)
qui save "`server'/distribute/GMD_2026_12.dta", replace
qui save "`server'/distribute/GMD_2027_01.dta", replace
qui count
local N_full = r(N)

* Country list
preserve
keep ISO3 countryname
qui duplicates drop
qui save "`server'/helpers/countrylist.dta", replace
restore

* Variable list, with and without the label column
qui ds ISO3 countryname id year income_group forecast_*, not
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

* Split files of 2027_01, built by the reference script
do "`root'/split/split_gmd.do" "`server'/distribute/GMD_2027_01.dta" "`server'/distribute/2027_01"
clear

* 2026_12: one variable file in a layout gmd does not know (no layout mark)
use ISO3 year nGDP in 1/50 using "`server'/distribute/GMD_2026_12.dta", clear
qui save "`server'/distribute/2026_12/by_variable/nGDP.dta", replace

* Raw files: labelled .dta and unlabelled CSV for nGDP; CSV only for pop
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

* Sources: a plain source, a country-specific one and one whose variables use another prefix
clear
input str12 source_name
"IMF_WEO"
"CS10_ITA"
"BIS_CPI"
end
export delimited using "`server'/helpers/source_list.csv", replace
clear
input str3 ISO3 int year double(IMF_WEO_nGDP IMF_WEO_pop)
"USA" 2000 1 10
"USA" 2001 2 11
"FRA" 2000 3 12
end
label data "Label shipped with the source file"
qui save "`server'/clean/combined/IMF_WEO.dta", replace
clear
input str3 ISO3 int year double(CS10_nGDP CS10_M3)
"ITA" 1900 1 5
"ITA" 1901 2 6
end
qui save "`server'/clean/combined/ITA_10.dta", replace
clear
input str3 ISO3 int year double(BIS_infl BIS_CPI)
"USA" 2000 2 100
"USA" 2001 3 103
end
qui save "`server'/clean/combined/BIS_CPI.dta", replace

* Citations
clear
input str20 source str244 citation
"GMD" "@techreport{GMD, title = {{The Global Macro Database}}, year = {2025}, URL = {http://www.nber.org/papers/w33714} }"
"Lehbib2025gmd" "@techreport{Lehbib2025gmd, title = {{GMD}}, year = {2025}, note = {Accessed: 2025-12-29} }"
"IMF_WEO" "@misc{IMF_WEO, title = {{World Economic Outlook}}, year = {2025} }"
end
export delimited using "`server'/helpers/bib_dataframe.csv", replace
clear

global GMD_ROOT "`server'"

* ==============================================================================
* TESTS
* ==============================================================================

* ---- lists and citations ----
di _n "=== lists"
outhas "2027_01" : gmd, version(list)
check `=r(found)==1 & r(rc)==0' "version(list) prints the versions"
cap noi gmd, version(LIST)
check `=_rc==0' "version(LIST) accepted in any case"
outhas "United States" : gmd, country(list)
check `=r(found)==1 & r(rc)==0' "country(list) prints the countries"
outhas "CS10_ITA" : gmd, sources(list)
check `=r(found)==1 & r(rc)==0' "sources(list) prints the sources"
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

di _n "=== cite() and print()"
outhas "note = {Data version: 2027\_01}" : gmd, cite(GMD)
check `=r(found)==1 & r(rc)==0' "cite(GMD) reports the most recent version"
outhas "note = {Data version: 2026\_12}" : gmd, cite(gmd) version(2026_12)
check `=r(found)==1 & r(rc)==0' "cite(GMD) version() reports that version"
outhas "Data version" : gmd, cite(lehbib2025gmd) version(2026_12)
check `=r(found)==0 & r(rc)==0' "other BibTeX entries carry no data version"
outhas "World Economic Outlook" : gmd, cite(imf_weo)
check `=r(found)==1 & r(rc)==0' "cite() finds a key in any case"
cap noi gmd, cite(banana)
check `=_rc==498' "unknown citation key rejected"
cap noi gmd, cite(GMD IMF_WEO)
check `=_rc==498' "two citation keys rejected"
scalar cit_text = 42
scalar tmp_line = 7
gmd, cite(GMD)
check `=scalar(cit_text)==42 & scalar(tmp_line)==7' "user scalars survive cite()"
scalar drop cit_text tmp_line
outhas "Data version: 2027_01." : gmd, print(GMD)
check `=r(found)==1 & r(rc)==0' "print(GMD) reports the most recent version"
outhas "Data version: 2026_12." : gmd, print(GMD) version(2026_12)
check `=r(found)==1 & r(rc)==0' "print(GMD) version() reports that version"
outhas "Data version" : gmd, print(Stata)
check `=r(found)==0 & r(rc)==0' "print(Stata) carries no data version"
cap noi gmd, print(banana)
check `=_rc==198' "unknown print() argument rejected"
cap noi gmd, cite(GMD) version(1999_01)
check `=_rc==498' "cite(GMD) with an unknown version rejected"

* ---- versions ----
di _n "=== version()"
cap noi gmd nGDP, version(1999_01)
check `=_rc==498' "unknown version rejected"
cap noi gmd nGDP, version(2026_12 2027_01)
check `=_rc==198' "two versions rejected"
gmd nGDP, version(Current) country(USA)
check `="`r(version)'"=="2027_01"' "version(current) loads the most recent version"
gmd nGDP, version(2026_12) country(USA)
check `="`r(version)'"=="2026_12"' "r(version) is the loaded version"
check `="`: data label'"=="Global Macro Database, version 2026_12"' "the data label states the version"

* ---- options that were removed ----
di _n "=== removed options"
gmd pop, country(USA) years(2000)
foreach opt in country vars sources cite {
    outhas "`opt'(load) is no longer available" : gmd, `opt'(load)
    check `=r(found)==1 & r(rc)==198' "`opt'(load) rejected with rc 198"
    cap noi gmd, `opt'(LOAD)
    check `=_rc==198' "`opt'(LOAD) rejected whatever its case"
}
cap noi gmd nGDP, save()
check `=_rc==198' "save() is no longer an option"
cap noi gmd nGDP, network(yes)
check `=_rc==198' "network() is no longer an option"
cap confirm variable pop, exact
check `=_rc==0 & _N==1' "the rejections leave the data in memory"

* ---- data in memory ----
di _n "=== clear protection"
gen x = 1
cap noi gmd nGDP, country(USA)
check `=_rc==4' "refuses to overwrite changed data (rc 4)"
cap noi gmd, vars(list)
check `=_rc==0' "a list is printed with changed data in memory"
cap confirm variable x
check `=_rc==0' "printing a list leaves the data in memory"
gmd nGDP, country(USA) clear
check `=_rc==0 & c(changed)==0' "clear proceeds, and the loaded data are not flagged as changed"
gmd pop, country(USA)
check `=_rc==0' "a second gmd call needs no clear"
cap noi gmd banana
cap confirm variable pop, exact
check `=_rc==0' "a rejected call leaves the data in memory"

* ---- option combinations ----
di _n "=== incompatible options"
cap noi gmd, sources(IMF_WEO) years(2000)
check `=_rc==198' "sources() with years() rejected"
cap noi gmd, sources(IMF_WEO) version(2026_12)
check `=_rc==198' "sources() with version() rejected"
cap noi gmd nGDP, raw income(H)
check `=_rc==198' "raw with income() rejected"
cap noi gmd nGDP, vars(banana)
check `=_rc==198' "unknown vars() argument rejected"
cap noi gmd ISO3
check `=_rc==498' "an identifying variable is rejected"

* ---- split downloads give what the full file gives ----
* Each call runs twice: on 2027_01, which has split files, and on 2026_12,
* which has the same data in the full file only.
di _n "=== split downloads match the full file"
local i = 0
foreach call in "nGDP" "ngdp POP" "nGDP pop CPI, country(USA FRA)" "rGDP, country(USA) years(1990/2000)" ///
    "M3, country(usa, fra gbr)" "forecast_nGDP" "nGDP forecast_ngdp, country(FRA)" "forecast_pop forecast_nGDP M3, country(USA FRA) years(2000/2030)" ", country(USA)" ", country(usa, fra gbr)" ", country(FRA) years(2000/2010)" {
    local ++i
    local comma = cond(strpos(`"`call'"', ","), "", ",")
    local kind = cond(substr(trim(`"`call'"'), 1, 1) == ",", "by_country", "by_variable")
    cap noi gmd `call' `comma' version(2026_12)
    local ok_full = (_rc == 0 & "`r(subset)'" == "" & _N > 0)
    tempfile full`i'
    qui save `full`i''
    cap noi gmd `call' `comma' version(2027_01)
    local ok_split = (_rc == 0 & "`r(subset)'" == "`kind'")
    samedata `full`i''
    check `=`ok_full' & `ok_split' & r(same)==1' `"gmd `call': `kind' files give the full-file result"'
}
gmd nGDP pop, version(2027_01)
check `="`: data label'"=="Global Macro Database, version 2027_01"' "split download carries the version label"
check `=c(changed)==0' "split download is not flagged as changed"
check `="`: char _dta[gmd_split]'`: char _dta[gmd_varorder]'"==""' "variable files leave no characteristics of their own"
gmd, country(USA) version(2027_01)
check `="`r(subset)'"=="by_country" & "`: char _dta[gmd_split]'`: char _dta[gmd_varorder]'"==""' "country files leave no characteristics of their own"
gmd
check `=_N==`N_full' & "`r(subset)'"=="" & "`r(version)'"=="2027_01"' "a call without filters reads the full file"

di _n "=== forecast flags"
gmd nGDP, country(FRA)
local n_ngdp = _N
gmd forecast_nGDP, country(FRA)
check `="`r(subset)'"=="by_variable" & "`r(varlist)'"=="forecast_nGDP" & _N==`n_ngdp'' "a flag alone comes from its variable file, with the rows of its variable"
gmd nGDP forecast_nGDP, country(FRA)
check `="`r(varlist)'"=="nGDP forecast_nGDP" & _N==`n_ngdp'' "a flag adds no rows to its variable"
gmd nGDP forecast_nGDP, country(FRA) version(2026_12)
check `="`r(subset)'"=="" & _N==`n_ngdp'' "the full file gives the same rows"
use "`server'/distribute/GMD_2027_01.dta", clear
qui count if ISO3 == "FRA" & !missing(forecast_nGDP)
check `=r(N) > `n_ngdp'' "(the flag itself covers more rows than the variable)"
clear
outhas "forecast_M3 is not a valid variable code" : gmd forecast_M3
check `=r(found)==1 & r(rc)==498' "a flag that does not exist is rejected"

di _n "=== cases that read the full file"
cap noi gmd *GDP
check `=_rc==0 & "`r(subset)'"=="" & _N>0' "a wildcard reads the full file"
cap noi gmd nGDP, version(2026_12)
check `=_rc==0 & "`r(subset)'"=="" & _N>50' "a variable file in an unknown layout is ignored"
cap noi gmd, version(2026_12) country(USA)
check `=_rc==0 & "`r(subset)'"=="" & _N>0' "a release without country files reads the full file"
use "`server'/distribute/GMD_2027_01.dta", clear
qui levelsof ISO3, local(isos)
local many ""
forvalues k = 1/30 {
    local many "`many' `: word `k' of `isos''"
}
clear
cap noi gmd, country(`many')
qui levelsof ISO3, local(got)
check `=_rc==0 & "`r(subset)'"=="" & `: word count `got''==30' "thirty countries read the full file"
cap noi gmd nGDP, income(H)
check `=_rc==0 & "`r(subset)'"==""' "income() reads the full file"

* ---- variables, countries, years, income groups ----
di _n "=== filters"
gmd NGDP Pop, country(usa, fra) years(2000/2001)
check `=r(N)==4 & r(k)==6 & "`r(varlist)'"=="nGDP pop"' "names in any case; r(N), r(k) and r(varlist) describe the loaded data"
qui levelsof ISO3, local(isos) clean
check `="`isos'"=="FRA USA" & _N==4' "comma-separated lower-case country codes"
cap noi gmd banana
check `=_rc==498' "an unknown variable is rejected"

* ---- variable names are checked before the data are fetched ----
* server_nolabel has the lists but no data, so a valid name fails at the download
di _n "=== variables: names checked first"
global GMD_ROOT "`scratch'/server_nolabel"
outhas "Unable to download" : gmd nGDP
check `=r(found)==1 & r(rc)==498' "a valid name goes on to the download"
outhas "banana is not a valid variable code" : gmd banana
check `=r(found)==1 & r(rc)==498' "an unknown variable is rejected before the download"
outhas "gmd, vars(list)" : gmd banana
check `=r(found)==1' "the message points to vars(list)"
outhas "banana fadsf are not valid variable codes" : gmd ngdp banana pop fadsf
check `=r(found)==1 & r(rc)==498' "only the unknown names are reported"
outhas "zz* is not a valid variable code" : gmd zz*
check `=r(found)==1 & r(rc)==498' "a wildcard that matches nothing is rejected"
outhas "Unable to download" : gmd *GDP NGDP
check `=r(found)==1' "wildcards and names in any case pass the check"

* ---- income groups are checked before anything is fetched ----
* The folder "nowhere" does not exist, so a valid call fails at the list of versions
di _n "=== income(): groups checked first"
global GMD_ROOT "`scratch'/nowhere"
outhas "Unable to access version information" : gmd pop, income(H)
check `=r(found)==1 & r(rc)==498' "a valid group goes on to the version check"
outhas "Invalid income group(s): banana" : gmd pop, income(banana)
check `=r(found)==1 & r(rc)==498' "an unknown income group is rejected before anything is fetched"
outhas "Invalid income group(s): banana" : gmd pop, income(H banana, low income)
check `=r(found)==1 & r(rc)==498' "only the unknown group is reported"
global GMD_ROOT "`server'"
cap noi gmd nGDP, years(1200)
check `=_rc==498' "years without observations are rejected"
gmd nGDP, country(USA) years(1990 2000/2002)
check `=_N==4' "years() accepts a list of years"
gmd pop, income(h) years(2000)
qui levelsof ISO3, local(isos) clean
check `="`isos'"=="FRA GBR USA"' "income(H) keeps the high-income countries"
cap confirm variable income_group
check `=_rc!=0' "income_group is dropped when variables are requested"
gmd pop, income(low income, High income) years(2000)
qui levelsof ISO3, local(isos) clean
check `="`isos'"=="FRA GBR MWI USA"' "income() accepts several groups written in full"
cap noi gmd pop, income(banana)
check `=_rc==498' "an unknown income group is rejected"
cap noi gmd pop, income(H) version(2026_10)
check `=_rc==498' "income() on a release without income groups is rejected"

* ---- country codes are checked before the data are fetched ----
di _n "=== country(): codes checked first"
outhas "ZZZ is not a valid ISO3 code" : gmd nGDP, country(ZZZ)
check `=r(found)==1 & r(rc)==498' "invalid ISO3 code rejected and named"
outhas "ZZZ QQQ are not valid ISO3 codes" : gmd nGDP, country(usa, zzz qqq)
check `=r(found)==1 & r(rc)==498' "invalid codes among several rejected and named"
outhas "ZZZ is not a valid ISO3 code" : gmd nGDP, country(ZZZ) version(2026_12)
check `=r(found)==1 & r(rc)==498' "the check covers earlier versions"
outhas "ZZZ is not a valid ISO3 code" : gmd nGDP, raw country(ZZZ)
check `=r(found)==1 & r(rc)==498' "raw: invalid code rejected"
outhas "ZZZ is not a valid ISO3 code" : gmd, sources(IMF_WEO) country(USA ZZZ)
check `=r(found)==1 & r(rc)==498' "sources(): invalid code rejected"
cap noi gmd, vars(list) country(ZZZ)
check `=_rc==0' "a list ignores country()"

* ---- raw data ----
di _n "=== raw"
gmd NGDP, raw
check `="`: variable label SRC1'"=="Raw label of SRC1" & "`r(version)'"=="2027_01"' "raw data of a later release come labelled from the .dta"
check `="`: data label'"=="Global Macro Database raw data, version 2027_01"' "raw data carry the raw-data version label"
gmd nGDP, raw version(2026_09)
check `="`: variable label SRC1'"=="" & _N==3' "raw data up to 2026_09 come from the CSV"
check `=ustrlen(countryname[1])==7' "raw CSV is read as UTF-8"
gmd pop, raw
check `=_N==3' "raw data fall back to the CSV when there is no .dta"
gmd nGDP, raw country(USA)
check `=_N==1' "raw data are filtered by country"
cap noi gmd banana, raw
check `=_rc==498' "raw data of an unknown variable rejected"
cap noi gmd CPI, raw
check `=_rc==498' "a variable without raw data is rejected"
cap noi gmd nGDP pop, raw
check `=_rc==498' "raw data of two variables rejected"

* ---- source data ----
di _n "=== sources"
gmd, sources(imf_weo)
check `=_N==3 & "`r(sources)'"=="IMF_WEO" & "`r(varlist)'"=="IMF_WEO_nGDP IMF_WEO_pop"' "sources() loads a source typed in any case"
check `="`: data label'"=="Label shipped with the source file"' "source data keep the label of their file"
gmd ngdp, sources(IMF_WEO) country(USA)
check `=_N==2 & "`r(varlist)'"=="IMF_WEO_nGDP"' "sources() with a variable and a country"
gmd, sources(cs10_ita)
check `=_N==2 & "`r(sources)'"=="CS10_ITA"' "sources(cs10_ita) loads ITA_10"
gmd m3, sources(ITA_10)
check `="`r(sources)'"=="CS10_ITA" & "`r(varlist)'"=="CS10_M3"' "a source typed as its file name, with a variable"
gmd infl, sources(BIS_CPI)
check `="`r(varlist)'"=="BIS_infl"' "source whose variables use another prefix"
outhas "It has data on nGDP pop" : gmd banana, sources(IMF_WEO)
check `=r(found)==1 & r(rc)==498' "unknown variable of a source rejected, naming the variables it has"
cap noi gmd, sources(banana)
check `=_rc==498' "unknown source rejected"
cap noi gmd, sources(IMF_WEO BIS_CPI)
check `=_rc==498' "two sources rejected"

global GMD_ROOT ""

di _n "=== SUMMARY: $fails failures"
if $fails > 0 exit 1
