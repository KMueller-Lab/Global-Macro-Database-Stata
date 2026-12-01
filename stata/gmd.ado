*! version 2.1.0 01dec2026 Mohamed Lehbib and Karsten Müller

********************************************************************************
* Initial set up and syntax
********************************************************************************

cap program drop gmd
program define gmd, rclass
    version 15.0

    * Define syntax with optional arguments for version, country, raw data, etc.
    syntax [anything] [, VErsion(string) COUntry(string) Years(numlist) INCome(string) Raw VARS(string) Sources(string) CITE(string) print(string) CLEAR]

    * Calculate number of variables
    local word_count = wordcount("`anything'")

    * The keywords list, load and current can be typed in any case
    foreach opt in version country vars sources cite {
        if inlist(lower("``opt''"), "list", "load", "current") {
            local `opt' = lower("``opt''")
        }
    }

    * The load keyword was removed from the package
    foreach opt in country vars sources cite {
        if "``opt''" == "load" {
            di as err "`opt'(load) is no longer available. Lists are printed with country(list), vars(list) and sources(list)."
            exit 198
        }
    }

    * vars() only accepts list
    if "`vars'" != "" & "`vars'" != "list" {
        di as err "Invalid option for vars(). The only valid argument is 'list'."
        exit 198
    }

    * Define the current internal package version
    local package_version = "2.1.0"

    * Address of the data server (the global GMD_ROOT points gmd to another copy of it)
    local gmd_root "https://gmd-releases.s3.ap-southeast-2.amazonaws.com/data"
    if "$GMD_ROOT" != "" local gmd_root "$GMD_ROOT"

    * APA-style citation of the GMD paper
    local gmd_apa "Müller, K., Xu, C., Lehbib, M., & Chen, Z. (2025). The Global Macro Database: A New International Macroeconomic Dataset (NBER Working Paper No. 33714)."

********************************************************************************
* Print option (Internal Helper)
* This is called by clickable links to display APA-style citations for the GMD
********************************************************************************
    local print_gmd = 0
    if "`print'" != "" {

        * The GMD citation reports the data version, so it is printed after the version check
        if strlower("`print'") == "gmd" {
            local print_gmd = 1
        }
        * Print Stata Journal citation
        else if strlower("`print'") == "stata" {
            di as text "Lehbib, M. & Müller, K. (2025). gmd: The Easy Way to Access the World's Most Comprehensive Macroeconomic Database. Working Paper."
            exit
        }
        * Handle invalid print arguments
        else {
            di as err "Invalid option for print(). valid arguments are 'GMD' or 'Stata'."
            exit 198
        }
    }

********************************************************************************
* Protect data in memory
* Like use, gmd does not replace unsaved data unless clear is specified
********************************************************************************
    local info_only = ("`print'`cite'" != "" | "`version'" == "list" | "`vars'" == "list" | "`sources'" == "list" | "`country'" == "list")
    if !`info_only' & "`clear'" == "" & c(changed) == 1 {
        di as err "no; data in memory would be lost"
        di as text "You have unsaved changes in memory. Add the {cmd:clear} option to replace the data, or save your work first."
        exit 4
    }

********************************************************************************
* Reject incompatible option combinations
********************************************************************************

    * Source datasets have no income group and are filtered by country only
    if "`sources'" != "" & ("`years'" != "" | "`income'" != "") {
        di as err "years() and income() cannot be combined with sources()."
        di as text "Those filters apply to the main GMD dataset, not the source datasets returned by sources()."
        exit 198
    }

    * Source datasets are not archived by version
    if "`sources'" != "" & "`version'" != "" & "`version'" != "list" {
        di as err "version() cannot be combined with sources()."
        di as text "Source datasets are not archived by version; sources() always returns the latest available file."
        di as text "For the source values used in a given release, load the raw data of a variable, e.g. {cmd:gmd nGDP, raw version(`version')}."
        exit 198
    }

    * Raw data have no income group
    if "`raw'" != "" & "`income'" != "" {
        di as err "The income() option cannot be combined with raw."
        di as text "income() needs the income_group column, which only the main GMD dataset carries."
        exit 198
    }

    * Variables that identify the observations are always loaded
    if inlist(strlower("`anything'"), "iso3", "year", "id", "countryname") {
        di as err "`anything' is an identifying variable loaded in the dataset, specify common variables"
        di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
        exit 498
    }

********************************************************************************
* Income option: check the groups before any data are downloaded
* Groups: High income, Upper middle income, Lower middle income, Low income
********************************************************************************
    if "`income'" != "" {

        * Turn each group typed by the user into one word
        local inc_in = lower("`income'")
        local inc_in : subinstr local inc_in "lower middle income" "lm", all
        local inc_in : subinstr local inc_in "upper middle income" "um", all
        local inc_in : subinstr local inc_in "lower middle" "lm", all
        local inc_in : subinstr local inc_in "upper middle" "um", all
        local inc_in : subinstr local inc_in "high income" "h", all
        local inc_in : subinstr local inc_in "low income" "l", all
        local inc_in = subinstr("`inc_in'", ",", " ", .)

        * Recognise the groups, accepting common abbreviations
        local income_codes ""
        local invalid_income ""
        foreach tok of local inc_in {
            if inlist("`tok'", "h", "high", "hic", "hi")                 local income_codes "`income_codes' h"
            else if inlist("`tok'", "um", "umc", "umic", "umi", "upper") local income_codes "`income_codes' um"
            else if inlist("`tok'", "lm", "lmc", "lmic", "lmi", "lower") local income_codes "`income_codes' lm"
            else if inlist("`tok'", "l", "low", "lic", "li")             local income_codes "`income_codes' l"
            else local invalid_income "`invalid_income' `tok'"
        }

        * Reject unrecognised income groups
        if "`invalid_income'" != "" {
            di as err "Invalid income group(s):`invalid_income'"
            di as text "Valid groups: High income, Upper middle income, Lower middle income, Low income."
            di as text "Abbreviations are allowed, e.g. H, UM, LM, L (or HIC, UMC, LMC, LIC)."
            exit 498
        }
    }

********************************************************************************
* Check version logic, determine which one to use
* The data in memory are preserved here and restored if gmd stops before the end
********************************************************************************
    preserve
    cap import delimited using "`gmd_root'/helpers/versions.csv", clear varnames(1)

    * Without the list of versions, gmd cannot continue
    if _rc != 0 {

        * The GMD citation is still printed, without the data version
        if `print_gmd' {
            di as text "`gmd_apa'"
            exit
        }
        di as err "Unable to access version information. Check your internet connection."
        exit 498
    }

    * Sort the versions (YYYY_MM), most recent first
    gsort -versions
    local package = version_package in 1
    local latest_version = versions in 1
    local selected_version "`latest_version'"
    qui levelsof versions, local(available_versions) clean

    * Check if the package is outdated, comparing the version numbers part by part
    foreach v in package package_version {
        local parts = subinstr("``v''", ".", " ", .)
        local `v'_num = real(word("`parts'", 1)) * 1e6 + real("0" + word("`parts'", 2)) * 1e3 + real("0" + word("`parts'", 3))
    }
    if !missing(`package_num') & `package_num' > `package_version_num' {
        di as text "There is a new version of the package. " "{stata ssc install gmd, replace:Click here to update.}"
    }

    * If user asks for list of versions, print and exit
    if "`version'" == "list" {
        foreach ver of local available_versions {
            di as text "`ver'"
        }
        di as text ""
        di as text `"For changes between versions, see {browse "https://www.globalmacrodata.com/data#release-notes":the release notes}."'
        exit
    }

    * Use the latest version
    else if "`version'" == "current" {
        di as text "Current version: `selected_version'"
    }

    * If user requests specific version, validate it exists
    else if "`version'" != "" {
        if wordcount("`version'") != 1 {
            di as err "Version must either be one specific version (`selected_version') or current."
            exit 198
        }
        if !`: list version in available_versions' {
            di as error "Error: Version `version' does not exist"
            di as text "Available versions: `available_versions'"
            exit 498
        }
        local selected_version "`version'"
    }

********************************************************************************
* Print option: APA-style citation of the GMD, with the data version
********************************************************************************
    if `print_gmd' {
        di as text "`gmd_apa' Data version: `selected_version'."
        exit
    }

********************************************************************************
* Cite option: Displays BibTeX codes
********************************************************************************
    if "`cite'" != "" {

        * Open bibliography file
        cap import delimited using "`gmd_root'/helpers/bib_dataframe.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to import the list of sources to cite. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }

        * Assert we are counting only one source
        if wordcount("`cite'") != 1 {
            di as err "Only one citation can be retrieved at a time"
            exit 498
        }

        * Assert the source exist
        qui keep if strlower(source) == strlower("`cite'")
        if _N == 0 {
            di as err "Source '`cite'' does not exist."
            di as text "Citation keys are the source names. To print them: " "{stata gmd, sources(list):gmd, sources(list)}"
            exit 498
        }

        * Get the citation and store in a scalar to preserve quotes
        tempname cit_text tmp_line
        scalar `cit_text' = citation[1]
        local p = `cit_text'

        * Insert a pipe (|) before fields (comma followed by space and word=)
        local p = ustrregexra(`"`p'"', ",\s*([a-zA-Z0-9_]+\s*=)", "," + "|" + "  " + "$1")

        * The GMD entry reports the data version in a note field (underscore escaped for LaTeX)
        local note_line ""
        if strlower("`cite'") == "gmd" & !ustrregexm(`"`p'"', "\bnote\s*=", 1) {
            local note_line = "  note = {Data version: " + subinstr("`selected_version'", "_", "\_", .) + "}"
            local p = ustrregexra(`"`p'"', ",?\s*\}\s*$", "," + "}")
        }

        * Insert a pipe (|) before the final closing bracket
        local p = ustrregexra(`"`p'"', "\}\s*$", "|" + "}")

        * Loop through the string, splitting by pipe (|) to print each field on a new line
        while `"`p'"' != "" {
            local pos = strpos(`"`p'"', "|")
            if `pos' == 0 {
                if `"`note_line'"' != "" di as text `"`note_line'"'
                di as text `"`p'"'
                local p ""
            }
            else {
                scalar `tmp_line' = substr(`"`p'"', 1, `pos'-1)
                di as text scalar(`tmp_line')
                local p = substr(`"`p'"', `pos'+1, .)
            }
        }
        exit
    }

********************************************************************************
* Country option: display the country list
********************************************************************************
    if "`country'" == "list" {
        cap use "`gmd_root'/helpers/countrylist.dta", clear
        if _rc != 0 {
            di `"Unable to access country list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }

        * Size the table to the longest country name
        keep countryname ISO3
        qui gen namelength = strlen(countryname)
        qui su namelength
        local cwidth = 12 + r(max)

        * Print the table
        di as text _newline "Available countries:" _newline
        di as text "{hline `cwidth'}"
        di as text "ISO3 code" _col(12) "Country name"
        di as text "{hline `cwidth'}"
        forvalues i = 1/`=_N' {
            di as text ISO3[`i'] _col(12) countryname[`i']
        }
        di as text "{hline `cwidth'}"
        exit
    }

********************************************************************************
* Country option: check the ISO3 codes before any data are downloaded
********************************************************************************
    if "`country'" != "" & "`vars'" == "" & "`sources'" != "list" {

        * Clean input string (remove commas, uppercase)
        local country = trim(itrim(upper(subinstr("`country'", ",", " ", .))))

        * Compare the codes with the country list
        cap use ISO3 using "`gmd_root'/helpers/countrylist.dta", clear
        if _rc == 0 {
            qui levelsof ISO3, local(known_iso) clean
            local invalid_countries : list country - known_iso
            local invalid_countries : list uniq invalid_countries
            if "`invalid_countries'" != "" {
                if wordcount("`invalid_countries'") == 1 di as err "`invalid_countries' is not a valid ISO3 code"
                else di as err "`invalid_countries' are not valid ISO3 codes"
                di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
                exit 498
            }
        }
    }

********************************************************************************
* Variables: check the names before any data are downloaded
********************************************************************************
    if "`anything'" != "" & "`raw'" == "" & "`sources'" == "" & "`vars'" == "" {

        * Names that can be requested: the listed variables, their forecast flags and the identifiers
        cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        if _rc == 0 {
            qui levelsof variables, local(known_vars) clean
            local known_vars "`known_vars' ISO3 year id countryname income_group"

            * Names are matched in any case and may contain wildcards
            local invalid_vars ""
            foreach tok of local anything {
                local found = 0
                foreach v of local known_vars {
                    if strmatch(lower("`v'"), lower("`tok'")) | strmatch(lower("forecast_`v'"), lower("`tok'")) local found = 1
                }
                if !`found' local invalid_vars "`invalid_vars' `tok'"
            }

            * Stop if a name matches no variable
            local invalid_vars = trim("`invalid_vars'")
            if "`invalid_vars'" != "" {
                if wordcount("`invalid_vars'") == 1 di as err "`invalid_vars' is not a valid variable code"
                else di as err "`invalid_vars' are not valid variable codes"
                di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
                exit 498
            }
        }
    }

********************************************************************************
* DATA LOADING BRANCHES
* These blocks are mutually exclusive (if/else if): each loads one dataset
* and the filters further below apply to whichever was loaded
********************************************************************************

    * --- BRANCH 1: SOURCES (Print the list of sources) ---
    if "`sources'" == "list" {
        cap import delimited using "`gmd_root'/helpers/source_list.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to load source list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }
        qui levelsof source_name, clean local(sourceloc)
        foreach indsource of local sourceloc {
            di as text "`indsource'"
        }
        exit
    }

    * --- BRANCH 2: SOURCES (Load specific source data) ---
    else if "`sources'" != "" {
        if "`raw'" != "" di as err "Note: raw option is specified, but this is implicit when using the sources option."

        * Enforce single source loading
        if wordcount("`sources'") > 1 {
            di as error "Warning: Please specify exactly one source."
            exit 498
        }

        * A country-specific source typed as its file name (ITA_10) is listed as CS10_ITA
        if regexm(upper("`sources'"), "^([A-Z][A-Z][A-Z])_([0-9]+)$") {
            local sources = "CS" + regexs(2) + "_" + regexs(1)
        }

        * Find the source in the list of sources, whatever its case
        cap import delimited using "`gmd_root'/helpers/source_list.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to access source list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }
        qui levelsof source_name if strlower(source_name) == strlower("`sources'"), local(found_source) clean
        if wordcount("`found_source'") != 1 {
            di as err "Invalid source name"
            di as text "To print the list of sources: " "{stata gmd, sources(list):gmd, sources(list)}"
            exit 498
        }
        local sources "`found_source'"

        * Country-specific sources (CS1_ARG) are stored as ARG_1.dta and name their variables CS1_*
        local src_file "`sources'"
        local src_prefix "`sources'_"
        if regexm("`sources'", "^CS([0-9]+)_([A-Z][A-Z][A-Z])$") {
            local src_file = regexs(2) + "_" + regexs(1)
            local src_prefix = "CS" + regexs(1) + "_"
        }

        * Load the source data
        cap use "`gmd_root'/clean/combined/`src_file'.dta", clear
        if _rc != 0 {
            di as err "Unable to load data for source '`sources''."
            di as text "Please check your internet connection or report this issue."
            exit 498
        }

        * If user requested specific variables, keep only those + IDs
        if "`anything'" != "" {

            * A few sources name their variables with another prefix (BIS_CPI holds BIS_infl)
            qui ds ISO3 year, not
            local srcvars `r(varlist)'
            local has_prefix = 0
            foreach v of local srcvars {
                if strpos(lower("`v'"), lower("`src_prefix'")) == 1 local has_prefix = 1
            }

            * In that case, use the prefix that all the variables share
            if !`has_prefix' {
                local common : word 1 of `srcvars'
                foreach v of local srcvars {
                    while "`common'" != "" & strpos("`v'", "`common'") != 1 {
                        local common = substr("`common'", 1, strlen("`common'") - 1)
                    }
                }
                local src_prefix = substr("`common'", 1, strrpos("`common'", "_"))
            }

            * Keep the requested variables
            gmd_resolve_vars `anything', prefix(`src_prefix')
            if "`r(invalid)'" != "" {
                local invalid_vars "`r(invalid)'"
                qui ren `src_prefix'* *
                qui ds ISO3 year, not
                di as err "This source doesn't have data on `invalid_vars'. It has data on `r(varlist)'."
                exit 498
            }
            qui keep ISO3 year `r(resolved)'
        }
    }

    * --- BRANCH 3: VARS (Print the list of variables) ---
    else if "`vars'" == "list" {
        cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to access variable list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }

        * The third column is the variable label, or the definition if the list has no labels
        local third "definition"
        cap confirm string variable label, exact
        if _rc == 0 local third "label"

        * Size the columns to the longest entries
        qui gen varlength  = strlen(variables)
        qui gen unitlength = strlen(units)
        qui gen thirdlength = strlen(`third')
        qui su varlength
        local varcol = r(max) + 2
        qui su unitlength
        local unitcol = `varcol' + r(max) + 2
        qui su thirdlength
        local tablewidth = min(`unitcol' + r(max), c(linesize))

        * Print the table
        di as text _newline "Available variables:" _newline
        di as text "{hline `tablewidth'}"
        di as text "Variable" _col(`varcol') "Units" _col(`unitcol') proper("`third'")
        di as text "{hline `tablewidth'}"
        forvalues i = 1/`=_N' {
            di as text variables[`i'] _col(`varcol') units[`i'] _col(`unitcol') `third'[`i']
        }
        di as text "{hline `tablewidth'}"
        exit
    }

    * --- BRANCH 4: RAW (Load the raw data of one variable) ---
    else if "`raw'" != "" {
        if `word_count' != 1 {
            di as error "Warning: Please specify exactly one variable."
            exit 498
        }

        * Find the variable in the list of variables, whatever its case
        cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to access variable list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            exit 498
        }
        qui levelsof variables if strlower(variables) == strlower("`anything'"), local(found_var) clean
        if wordcount("`found_var'") != 1 {
            di as err "`anything' is not a valid variable code"
            di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
            exit 498
        }
        local anything "`found_var'"

        * Releases after 2026_09 provide the raw data as a labelled Stata file
        local raw_rc = 1
        if "`selected_version'" > "2026_09" {
            cap use "`gmd_root'/distribute/`anything'_`selected_version'.dta", clear
            local raw_rc = _rc
        }

        * Otherwise load the CSV file
        if `raw_rc' != 0 {
            cap import delimited using "`gmd_root'/distribute/`anything'_`selected_version'.csv", clear case(preserve) varnames(1) encoding(utf-8)
            local raw_rc = _rc
        }
        if `raw_rc' != 0 {
            di as err "Variable `anything' does not have raw data in version `selected_version'."
            exit 498
        }
        di as text "Loaded raw data on `anything'"
    }

    * --- BRANCH 5: MAIN DATASET ---
    else {

        * Download only the requested variables or countries if the release has split files
        local split_kind ""
        if ("`anything'" != "" | "`country'" != "") & "`income'" == "" {
            local split_country ""
            if "`country'" != "" local split_country "country(`country')"
            cap gmd_load_split `anything', root("`gmd_root'") version(`selected_version') `split_country'
            if _rc == 0 local split_kind "`r(kind)'"
        }

        * Otherwise download the full dataset
        if "`split_kind'" == "" {
            cap use "`gmd_root'/distribute/GMD_`selected_version'.dta", clear
            if _rc != 0 {
                di as err "Unable to download GMD_`selected_version'.dta. Check your internet connection."
                di `"If the problem persists, please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
                exit 498
            }
        }

        * Remove the marks that the split files carry
        char _dta[gmd_split]
        char _dta[gmd_varorder]

        * Keep the requested variables
        if "`anything'" != "" {

            * Variable names are matched in any case (ngdp loads nGDP) and may contain wildcards (*_GDP)
            gmd_resolve_vars `anything'
            local invalid_vars "`r(invalid)'"
            local anything "`r(resolved)'"
            if "`invalid_vars'" != "" {
                if wordcount("`invalid_vars'") == 1 di as err "`invalid_vars' is not a valid variable code"
                else di as err "`invalid_vars' are not valid variable codes"
                di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
                exit 498
            }

            * Retain income_group so the income() filter can run below
            local keep_income ""
            cap confirm variable income_group, exact
            if "`income'" != "" & _rc == 0 local keep_income "income_group"

            * A forecast flag follows the rows of its variable
            local rowvars ""
            foreach v of local anything {
                local rowvar = regexr("`v'", "^forecast_", "")
                cap confirm variable `rowvar', exact
                if _rc != 0 local rowvar "`v'"
                local rowvars "`rowvars' `rowvar'"
            }

            * Keep observations after first year with data
            qui egen valid_count = rownonmiss(`rowvars'), strok
            qui bysort ISO3 (year): drop if sum(valid_count) == 0
            qui drop valid_count
            qui keep ISO3 year id countryname `keep_income' `anything'
        }
    }

********************************************************************************
* Country option (filtering)
* Applies to whichever dataset is currently loaded in memory
********************************************************************************
    if "`country'" != "" {

        * Flag the requested countries and collect the codes without data
        qui gen keep_country = 0
        local invalid_countries ""
        foreach iso of local country {
            qui count if ISO3 == "`iso'"
            if r(N) == 0 local invalid_countries "`invalid_countries' `iso'"
            qui replace keep_country = 1 if ISO3 == "`iso'"
        }

        * Stop if a country has no data
        local invalid_countries = trim("`invalid_countries'")
        if "`invalid_countries'" != "" {
            if wordcount("`country'") == 1 di as err "Country code is invalid or no data for this country in source."
            else if wordcount("`invalid_countries'") == 1 di as err "`invalid_countries' is not a valid ISO3 code"
            else di as err "`invalid_countries' are not valid ISO3 codes"
            di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
            exit 498
        }

        * Keep the requested countries
        qui keep if keep_country == 1
        drop keep_country
    }

********************************************************************************
* Years option (filtering)
********************************************************************************
    if "`years'" != "" {

        * Flag the requested years
        qui gen keep_year = 0
        foreach yr of numlist `years' {
            qui replace keep_year = 1 if year == `yr'
        }

        * Stop if no observation is left
        qui count if keep_year == 1
        if r(N) == 0 {
            di as err "No observations found for the requested year(s): `years'."
            di as text "Load the data without the years() option to see which years are available."
            exit 498
        }

        * Keep the requested years
        qui keep if keep_year == 1
        drop keep_year
    }

********************************************************************************
* Income option (filtering)
* The groups were checked at the top, which left their codes in income_codes
********************************************************************************
    if "`income'" != "" {

        * The earliest releases have no income group
        cap confirm variable income_group, exact
        if _rc != 0 {
            di as err "The income() option is not available for version `selected_version', which has no income groups."
            exit 498
        }

        * Flag the countries in the requested groups
        qui gen keep_income = 0
        foreach g of local income_codes {
            if "`g'" == "h"  qui replace keep_income = 1 if income_group == "High income"
            if "`g'" == "um" qui replace keep_income = 1 if income_group == "Upper middle income"
            if "`g'" == "lm" qui replace keep_income = 1 if income_group == "Lower middle income"
            if "`g'" == "l"  qui replace keep_income = 1 if income_group == "Low income"
        }

        * Stop if no observation is left
        qui count if keep_income == 1
        if r(N) == 0 {
            di as err "No observations found for the requested income group(s): `income'."
            exit 498
        }

        * Keep the requested groups
        qui keep if keep_income == 1
        drop keep_income

        * Drop income_group if the user requested specific variables
        if "`anything'" != "" drop income_group
    }

********************************************************************************
* Display dataset descriptives
********************************************************************************

    * Drop variables that are completely missing in the filtered subset
    foreach v of varlist _all {
        qui count if !missing(`v')
        if r(N) == 0 drop `v'
    }

    * Count the variables other than the identifiers
    qui ds
    local idvars "ISO3 year id countryname"
    local datavars `r(varlist)'
    local datavars : list datavars - idvars
    local n_vars : word count `datavars'

    * If no data variables remain, warn user
    if `n_vars' == 0 {
        di as err "The database has no data on `anything' for `country'"
        exit 498
    }

    * Print GMD information and relevant papers to cite
    di as text "Global Macro Database by Müller, Xu, Lehbib, and Chen (2025)"
    di as text `"Website: {browse "https://www.globalmacrodata.com"}"'
    di as text ""
    di as text "When using these data, please cite:"
    di as text "{stata gmd, cite(GMD) version(`selected_version'):[BibTeX code]} " `"{stata gmd, print(GMD) version(`selected_version'): [APA-style citation]}"'
    di as text ""
    di as text "When using the gmd Stata command, please further cite:"
    di as text "{stata gmd, cite(lehbib2025gmd):[BibTeX code]} " `"{stata gmd, print(Stata): [APA-style citation]}"'
    di as text ""

    * Print the size of the dataset and its version
    di as text "Final dataset: `=_N' observations for `n_vars' " plural(`n_vars', "variable")
    if "`sources'" != "" di as text "Source: `sources' (latest available file; source data are not versioned)"
    else di as text "Version: `selected_version'"

    * Record the version in the data label, which use and describe display
    if "`raw'" != "" label data "Global Macro Database raw data, version `selected_version'"
    else if "`sources'" == "" label data "Global Macro Database, version `selected_version'"

    * Keep the loaded data, without flagging them as unsaved changes
    restore, not
    tempfile gmd_loaded
    qui save `gmd_loaded'

    * Stored results
    return local varlist "`datavars'"
    return scalar N = _N
    return scalar k = c(k)
    if "`split_kind'" != "" return local subset "`split_kind'"
    if "`sources'" != "" return local sources "`sources'"
    else return local version "`selected_version'"

end

********************************************************************************
* Helper: load some variables or countries from the split files of a release
* Variable list: merge by_variable/<variable>.dta and add the country names
* Countries only: append by_country/<ISO3>.dta
* Stops with an error if the release has no such files; gmd then downloads the
* full dataset. The files are built by split/split_gmd.do
********************************************************************************
cap program drop gmd_load_split
program define gmd_load_split, rclass
    syntax [anything], root(string) version(string) [country(string)]
    local base "`root'/distribute/`version'"

    * --- Variables ---
    if "`anything'" != "" {

        * Many variables or wildcards: the full dataset is the better download
        if wordcount("`anything'") > 20 | regexm("`anything'", "[^A-Za-z0-9_ ]") exit 498

        * Find the variables in the list of variables, whatever their case
        import delimited using "`root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        local resolved ""
        local flags ""
        foreach tok of local anything {

            * A forecast flag (forecast_nGDP) is stored in the file of its variable
            local name "`tok'"
            if strpos(lower("`tok'"), "forecast_") == 1 local name = substr("`tok'", 10, .)
            qui levelsof variables if strlower(variables) == strlower("`name'"), local(found_var) clean
            if wordcount("`found_var'") != 1 exit 498
            local resolved "`resolved' `found_var'"
            if "`name'" != "`tok'" local flags "`flags' forecast_`found_var'"
        }
        local resolved : list uniq resolved

        * Merge the variable files, with the forecast flags that were requested
        tempfile merged
        local first = 1
        foreach v of local resolved {
            use "`base'/by_variable/`v'.dta", clear
            if "`: char _dta[gmd_split]'" != "1" exit 498
            local flag "forecast_`v'"
            local flag : list flag & flags
            keep ISO3 year `v' `flag'
            if !`first' qui merge 1:1 ISO3 year using `merged', nogen
            qui save `merged', replace
            local first = 0
        }

        * Add the country names and ids
        use "`base'/countries.dta", clear
        if "`: char _dta[gmd_split]'" != "1" exit 498
        local varorder : char _dta[gmd_varorder]
        qui merge 1:m ISO3 using `merged', assert(match master) keep(match) nogen

        * Order the variables as in the full dataset
        qui ds
        local present `r(varlist)'
        local ordered : list varorder & present
        order `ordered'
        sort ISO3 year
        return local kind "by_variable"
    }

    * --- Countries ---
    else {

        * Many countries: the full dataset is the better download
        local country = upper(subinstr("`country'", ",", " ", .))
        local country : list uniq country
        if wordcount("`country'") > 25 exit 498

        * Append the country files
        tempfile appended
        local first = 1
        foreach c of local country {
            use "`base'/by_country/`c'.dta", clear
            if "`: char _dta[gmd_split]'" != "1" exit 498
            if !`first' qui append using `appended'
            qui save `appended', replace
            local first = 0
        }
        sort ISO3 year
        return local kind "by_country"
    }
end

********************************************************************************
* Helper: find the requested variables among the variables in memory
* Names are matched in any case (ngdp finds nGDP) and may contain the wildcards
* * and ?; prefix() is added before matching (source data name their variables
* <source>_<variable>). Returns r(resolved) and r(invalid)
********************************************************************************
cap program drop gmd_resolve_vars
program define gmd_resolve_vars, rclass
    syntax anything [, prefix(string)]
    qui ds
    local allvars `r(varlist)'
    local resolved ""
    local invalid ""
    foreach tok of local anything {

        * Collect the variables whose name matches
        local found ""
        foreach v of local allvars {
            if strmatch(lower("`v'"), lower("`prefix'`tok'")) local found "`found' `v'"
        }
        if "`found'" == "" local invalid "`invalid' `tok'"
        local resolved "`resolved' `found'"
    }

    * Identifiers are always kept and are not part of the selection
    local ids "ISO3 year id countryname"
    local resolved : list resolved - ids
    local resolved : list uniq resolved
    local invalid = trim("`invalid'")
    return local resolved "`resolved'"
    return local invalid "`invalid'"
end
