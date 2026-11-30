* ==============================================================================
* split_gmd.do
*
* Splits one GMD release file into the subset files that gmd downloads when a
* user asks for some countries or some variables only (split layout 1). It is
* the reference for the release pipeline: run it on GMD_<version>.dta and
* upload the three outputs to data/distribute/<version>/ on the server.
*
*   by_country/<ISO3>.dta       all variables, rows of one country
*   by_variable/<variable>.dta  ISO3, year, the variable and its
*                               forecast_<variable> flag (when one exists). For
*                               each country the rows start in the first year
*                               with data and run to the end of the panel;
*                               countries without data have no rows
*   countries.dta               ISO3, countryname and id, one row per country;
*                               gmd merges it onto the variable files
*   file_sizes.csv              one row per file with its size in bytes
*
* gmd rebuilds exactly what the full file would give: merging variable files on
* ISO3 and year yields the rows from the first year in which any requested
* variable has data, which is the rule gmd applies to the full file.
*
* Every file carries _dta[gmd_split] "1" (the layout gmd expects) and has the
* data signature of the full release removed, since it does not describe a
* subset. countries.dta also carries the variable order of the full file in
* _dta[gmd_varorder]. Files are passed through -compress- before saving.
* income_group and id are country attributes, not macro variables, so they get
* no file in by_variable.
*
* Usage (from the repository root):
*   stata-mp -b do split/split_gmd.do "<path to GMD_YYYY_MM.dta>" [outdir]
* outdir defaults to "split". For a release, outdir is the folder that is
* uploaded as data/distribute/<version>.
* ==============================================================================

version 16
args input outdir

if `"`input'"' == "" {
    di as err "Give the path to a GMD .dta file as the first argument."
    exit 198
}
confirm file `"`input'"'
if `"`outdir'"' == "" local outdir "split"

* Output folders; remove subsets left by an earlier run so the size table
* describes this input only
cap mkdir `"`outdir'"'
foreach sub in by_country by_variable {
    cap mkdir `"`outdir'/`sub'"'
    local old : dir `"`outdir'/`sub'"' files "*.dta"
    foreach f of local old {
        erase `"`outdir'/`sub'/`f'"'
    }
}

tempname sizes
tempfile sizefile
postfile `sizes' str12 bucket str40 name long nobs int nvars double bytes ///
    using `sizefile'

use `"`input'"', clear
local N_full = _N
isid ISO3 year
sort ISO3 year

* A subset is not the signed release
cap datasignature clear
char _dta[gmd_split] "1"
qui ds
local varorder `r(varlist)'

* ------------------------------------------------------------------------------
* Country lookup
* ------------------------------------------------------------------------------
preserve
keep ISO3 countryname id
qui duplicates drop
isid ISO3
sort ISO3
char _dta[gmd_varorder] "`varorder'"
qui compress
local target `"`outdir'/countries.dta"'
qui save `"`target'"', replace
qui checksum `"`target'"'
post `sizes' ("lookup") ("countries") (_N) (c(k)) (r(filelen))
restore

* ------------------------------------------------------------------------------
* By country
* ------------------------------------------------------------------------------
qui levelsof ISO3, local(countries)
local n_countries : word count `countries'

foreach c of local countries {
    preserve
    qui keep if ISO3 == "`c'"
    qui compress
    local target `"`outdir'/by_country/`c'.dta"'
    qui save `"`target'"', replace
    qui checksum `"`target'"'
    post `sizes' ("by_country") ("`c'") (_N) (c(k)) (r(filelen))
    restore
}

* ------------------------------------------------------------------------------
* By variable
* ------------------------------------------------------------------------------
* (income_group and the forecast flags are absent from the earliest releases)
local skip "ISO3 countryname id year"
cap confirm variable income_group, exact
if _rc == 0 local skip "`skip' income_group"
cap unab flags : forecast_*
if _rc == 0 local skip "`skip' `flags'"
qui ds `skip', not
local variables `r(varlist)'
local n_variables : word count `variables'

foreach v of local variables {
    local flag ""
    cap confirm variable forecast_`v', exact
    if _rc == 0 local flag "forecast_`v'"

    preserve
    keep ISO3 year `v' `flag'

    * Rows before a country's first year with data are never returned by gmd
    qui bysort ISO3 (year): drop if sum(!missing(`v')) == 0
    sort ISO3 year
    qui compress
    local target `"`outdir'/by_variable/`v'.dta"'
    qui save `"`target'"', replace
    qui checksum `"`target'"'
    post `sizes' ("by_variable") ("`v'") (_N) (c(k)) (r(filelen))
    restore
}

postclose `sizes'

* ------------------------------------------------------------------------------
* Size table
* ------------------------------------------------------------------------------
use `sizefile', clear
gen double megabytes = bytes / 1e6
gsort bucket -bytes
format megabytes %9.3f
format bytes %12.0f
export delimited using `"`outdir'/file_sizes.csv"', replace datafmt

di as text "Input rows: `N_full'; countries: `n_countries'; variables: `n_variables'"
foreach b in by_country by_variable {
    qui count if bucket == "`b'"
    local n = r(N)
    qui su bytes if bucket == "`b'"
    local total = r(sum)
    local biggest = r(max)
    qui levelsof name if bucket == "`b'" & bytes == `biggest', local(who) clean
    di as text "`b': `n' files, total " %9.2f `total'/1e6 " MB, largest `who' at " ///
        %9.3f `biggest'/1e6 " MB"
}
