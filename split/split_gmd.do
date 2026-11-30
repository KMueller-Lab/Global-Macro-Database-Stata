* ==============================================================================
* split_gmd.do
*
* Splits one GMD release file into small subsets and records their sizes, to
* measure how much a user would download when asking for a single country or a
* single variable.
*
*   by_country/<ISO3>.dta      all variables, rows of one country
*   by_variable/<variable>.dta ISO3, countryname, year, the variable and its
*                              forecast_<variable> flag (when one exists); rows
*                              where the variable is missing are dropped
*   file_sizes.csv             one row per file with its size in bytes
*
* Every subset is passed through -compress- before saving, so sizes are the
* smallest lossless Stata storage. income_group and id are country attributes,
* not macro variables, so they get no file in by_variable.
*
* Usage (from the repository root):
*   stata-mp -b do split/split_gmd.do "<path to GMD_YYYY_MM.dta>" [outdir]
* outdir defaults to "split".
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
tempfile sizefile allrows
postfile `sizes' str12 bucket str40 name long nobs int nvars double bytes ///
    double bytes_all_rows using `sizefile'

use `"`input'"', clear
local N_full = _N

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
    post `sizes' ("by_country") ("`c'") (_N) (c(k)) (r(filelen)) (.)
    restore
}

* ------------------------------------------------------------------------------
* By variable
* ------------------------------------------------------------------------------
qui ds ISO3 countryname id year income_group forecast_*, not
local variables `r(varlist)'
local n_variables : word count `variables'

foreach v of local variables {
    local flag ""
    cap confirm variable forecast_`v', exact
    if _rc == 0 local flag "forecast_`v'"

    preserve
    keep ISO3 countryname year `v' `flag'

    * Size if every country-year row were kept
    qui compress
    qui save `allrows', replace
    qui checksum `allrows'
    local bytes_all = r(filelen)

    * Distributed version: only rows that carry a value
    qui drop if missing(`v')
    qui compress
    local target `"`outdir'/by_variable/`v'.dta"'
    qui save `"`target'"', replace
    qui checksum `"`target'"'
    post `sizes' ("by_variable") ("`v'") (_N) (c(k)) (r(filelen)) (`bytes_all')
    restore
}

postclose `sizes'

* ------------------------------------------------------------------------------
* Size table
* ------------------------------------------------------------------------------
use `sizefile', clear
gen double megabytes = bytes / 1e6
gen double megabytes_all_rows = bytes_all_rows / 1e6
gsort bucket -bytes
format megabytes megabytes_all_rows %9.3f
format bytes bytes_all_rows %12.0f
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
