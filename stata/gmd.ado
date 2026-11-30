*! version 2.1.0 29sep2026 Mohamed Lehbib and Karsten Müller

********************************************************************************
* Initial set up and syntax 
********************************************************************************

cap program drop gmd
program define gmd, rclass
    version 15.0

    * Capture the raw command line so we can tell whether save() was specified
    * (syntax cannot distinguish an empty save() from save() being absent).
    local rawcmd `"`0'"'

    * Define syntax with optional arguments for version, country, raw data, etc.
    syntax [anything] [, VErsion(string) COUntry(string) Years(numlist) INCome(string) Raw VARS(string) Sources(string) CITE(string) print(string) Network(string) SAVE(string asis) CLEAR]
    
    * Calculate number of variables 
    local word_count = wordcount("`anything'")

    * The keywords list, load and current are matched case-insensitively
    foreach opt in version country vars sources cite {
        if inlist(lower(`"``opt''"'), "list", "load", "current") {
            local `opt' = lower(`"``opt''"')
        }
    }

    * country(load) was removed from the package: it must not be read as an
    * ISO3 code. The country list is printed by country(list).
    if "`country'" == "load" {
        di as err "country(load) is no longer available."
        di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
        exit 198
    }

    * vars() only accepts list or load
    if "`vars'" != "" & "`vars'" != "list" & "`vars'" != "load" {
        di as err "Invalid option for vars(). Valid arguments are 'list' or 'load'."
        exit 198
    }

    * network() switches the internet check off; only yes-style values do so,
    * so that network(no) is not silently read as its opposite
    if `"`network'"' != "" {
        if !inlist(lower(trim(`"`network'"')), "yes", "y", "on", "true", "1") {
            di as err `"Invalid value for network(): `network'. Use network(yes) to bypass the internet check."'
            exit 198
        }
    }

    * --- Parse the save() option ---------------------------------------------
    * save() stores the data locally. Forms:
    *   save()                       save to the current working directory
    *   save(replace)                save to the current working directory, overwrite
    *   save("/full/path")           save to that existing folder
    *   save("/full/path", replace)  save to that folder, overwrite
    local save_specified = 0
    if regexm(lower(`"`rawcmd'"'), "save[ ]*[(]") | `"`save'"' != "" {
        local save_specified = 1
    }
    local save_dir ""
    local save_replace = 0
    if `save_specified' {
        local svcontent = trim(`"`save'"')
        if `"`svcontent'"' != "" {
            local cpos = strrpos(`"`svcontent'"', ",")
            local tail = ""
            if `cpos' > 0 {
                local tail = trim(substr(`"`svcontent'"', `cpos' + 1, .))
            }
            if lower(`"`tail'"') == "replace" {
                local save_replace = 1
                local save_dir = trim(substr(`"`svcontent'"', 1, `cpos' - 1))
            }
            else if lower(`"`svcontent'"') == "replace" {
                local save_replace = 1
                local save_dir ""
            }
            else {
                local save_dir `"`svcontent'"'
            }
        }
        * Strip surrounding double quotes from the path, if present
        if substr(`"`save_dir'"', 1, 1) == char(34) & substr(`"`save_dir'"', -1, 1) == char(34) {
            local save_dir = substr(`"`save_dir'"', 2, strlen(`"`save_dir'"') - 2)
        }
    }

    * --- Read the data-directory pointer --------------------------------------
    * A one-line text file in the personal directory holding the full path to
    * the user's chosen data folder. It persists across Stata sessions.
    local pointer "`c(sysdir_personal)'gmd_datadir.txt"
    local datadir ""
    cap confirm file "`pointer'"
    if _rc == 0 {
        tempname pf
        cap file open `pf' using "`pointer'", read text
        if _rc == 0 {
            file read `pf' datadir
            file close `pf'
            local datadir = trim(`"`datadir'"')
        }
    }

    * The current working directory takes precedence over the remembered folder
    * whenever it already holds GMD data. Each project can therefore keep its own
    * copy (and version) of the data next to its do-files.
    * A pinned version missing from the working directory is still looked up in
    * the remembered folder (pointerdir).
    local pointerdir `"`datadir'"'
    gmd_local_versions `"`c(pwd)'"'
    if "`r(latest)'" != "" {
        local datadir `"`c(pwd)'"'
    }
	
     
********************************************************************************
* Setting package version
********************************************************************************

    * Define the current internal package version
    local package_version = "2.1.0"

    * Root of the data server. The global GMD_ROOT replaces it, for the test
    * suite and for mirrors: a folder or URL holding helpers/ and distribute/.
    local gmd_root "https://gmd-releases.s3.ap-southeast-2.amazonaws.com/data"
    if `"$GMD_ROOT"' != "" local gmd_root `"$GMD_ROOT"'
 
********************************************************************************
* Print option (Internal Helper)
* This is called by clickable links to display APA-style citations for the GMD
********************************************************************************
    local print_gmd = 0
    if "`print'" != "" {
        
        * The GMD NBER Paper citation reports the data version, which the
        * version check further below resolves, so it is printed after it
        if strlower("`print'") == "gmd" {
            local print_gmd = 1
        }
        * Print Stata Journal citation
        else if strlower("`print'") == "stata" {
            di as text "Lehbib, M. & Müller, K. (2025). gmd: The Easy Way to Access the World's Most Comprehensive Macroeconomic Database. Working Paper."
            * Exit immediately so this helper doesn't run the rest of the program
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
* Refuse to replace unsaved data in memory unless clear is specified, mirroring
* Stata's use/clear convention. Display-only calls (lists, single citations) are
* exempt because they preserve/restore the user's data.
********************************************************************************
    local info_only = 0
    if "`print'" != "" local info_only = 1
    if "`version'" == "list" local info_only = 1
    if "`cite'" != "" & "`cite'" != "load" local info_only = 1
    if "`vars'" == "list" local info_only = 1
    if "`sources'" == "list" local info_only = 1
    if "`country'" == "list" local info_only = 1
    if !`info_only' & "`clear'" == "" & c(changed) == 1 {
        di as err "no; data in memory would be lost"
        di as text "You have unsaved changes in memory. Add the {cmd:clear} option to replace the data, or save your work first."
        exit 4
    }

********************************************************************************
* Reject incompatible option combinations
* years() and income() are post-load filters applied near the end of the
* program and are defined for the main dataset (years() also for raw data).
* Source datasets carry no income_group column, so catch the combination up
* front rather than silently ignoring the filter.
********************************************************************************
    if "`sources'" != "" & ("`years'" != "" | "`income'" != "") {
        di as err "years() and income() cannot be combined with sources()."
        di as text "Those filters apply to the main GMD dataset, not the source datasets returned by sources()."
        exit 198
    }
    * Source datasets are stored as a single, unversioned file per source, so
    * version() cannot select a vintage of them. Reject the combination rather
    * than silently returning the current file under a version the user pinned.
    if "`sources'" != "" & "`version'" != "" & "`version'" != "list" {
        di as err "version() cannot be combined with sources()."
        di as text "Source datasets are not archived by version; sources() always returns the latest available file."
        di as text "For the source values used in a given release, load the raw data of a variable, e.g. {cmd:gmd nGDP, raw version(`version')}."
        exit 198
    }
    if "`raw'" != "" & "`income'" != "" {
        di as err "The income() option cannot be combined with raw."
        di as text "income() needs the income_group column, which only the main GMD dataset carries."
        exit 198
    }

********************************************************************************
* Compares package version against data version in CSV
* Check version logic, determine which one to use 
* Check if the user has internet by trying to fetch the versions.csv 
********************************************************************************

    * A pinned version that is already stored locally needs no internet access:
    * load exactly that file and skip the version check. Calls that read other
    * files from the server (raw, sources, cite, vars, country list, save)
    * still go through the check below.
    local main_call = ("`raw'`sources'`cite'`vars'`print'" == "" & "`country'" != "list")
    local skip_net = 0
    local split_loaded = 0
    local split_kind ""

    * save() stores the main dataset; it has no meaning for the other calls
    if `save_specified' & (!`main_call' | "`version'" == "list") {
        di as err "save() can only be used when loading the main GMD dataset."
        di as text "It cannot be combined with raw, sources(), cite(), vars(), country(list) or version(list)."
        exit 198
    }
    if regexm("`version'", "^[0-9][0-9][0-9][0-9]_[0-9][0-9]$") & !`save_specified' & `main_call' {
        gmd_find_version `version', dirs(`"`datadir'"' `"`pointerdir'"')
        if `"`r(file)'"' != "" {
            local skip_net = 1
            local selected_version "`version'"
            local gmd_df `"`r(file)'"'
            local saved_gmd "yes"
            di as text "Loading the local version (GMD_`version')."
        }
    }

    if !`skip_net' {
    preserve
    cap import delimited using "`gmd_root'/helpers/versions.csv", clear varnames(1)
	
    if _rc == 0 {
        * Parse version strings (YYYY_MM) into sortable numbers
        qui gen year = substr(versions, 1, 4)
        qui gen month = substr(versions, -2, 2)
        qui destring year month, replace
        gsort -year -month
        
        * Check if package is outdated
        local package = version_package in 1 
        gmd_newer "`package'" "`package_version'"
        if r(newer) {
            di as text "There is a new version of the package. " "{stata ssc install gmd, replace:Click here to update.}"
        }
        qui drop version_package
        local selected_version = versions in 1   
        local latest_version = versions in 1
        qui levelsof versions, local(available_versions) clean
        
        * If user asks for list of versions, print and exit
        if "`version'" == "list" {
            foreach ver of local available_versions {
                di as text "`ver'"
            }
            di as text ""
            di as text `"For changes between versions, see {browse "https://www.globalmacrodata.com/data#release-notes":the release notes}."'
            restore 
            exit 
        }
        * If user requests specific version, validate it exists
        else if "`version'" != "" {
			* Assert version is one word 
			cap assert wordcount("`version'") == 1
			if _rc != 0 {
				local selected_version = versions in 1
				di as err "Version must either be one specific version (`selected_version') or current."
				restore 
				exit 198
			}
			
            if `: list version in available_versions' {
                * If version exists, set local to the desired version 
				local selected_version "`version'"
            }
			else if "`version'" == "current" {
				* Use the latest version (already stored in selected_version)
				local selected_version = versions in 1
				di as text "Current version: `selected_version'"
			}
            else {
                di as error "Error: Version `version' does not exist"
                di as text "Available versions: `available_versions'"
                restore
                exit 498
            }
        }
    }
    else {
		
		* print(GMD) shows a fixed citation, so it also works offline. Without
		* the list of versions the most recent one is unknown: only a version
		* typed in version() is reported.
		if `print_gmd' {
			restore
			local print_version ""
			if regexm("`version'", "^[0-9][0-9][0-9][0-9]_[0-9][0-9]$") local print_version "`version'"
			gmd_print_gmd "`print_version'"
			exit
		}
		
		* The user either doesn't have internet, or the URL is down. 
		cap import delimited using "https://raw.githubusercontent.com/KMueller-Lab/Global-Macro-Database/refs/heads/main/data/helpers/versions.csv", clear varnames(1)
		
		if _rc == 0 {
			* The user has internet, but the AWS is not responding. 
			* Check for updates 
			qui gen year = substr(versions, 1, 4)
			qui gen month = substr(versions, -2, 2)
			qui destring year month, replace
			gsort -year -month
			
			* Check if package is outdated
			local package = version_package in 1 
			gmd_newer "`package'" "`package_version'"
			if r(newer) {
				di as text "There is a new version of the package. " "{stata ssc install gmd, replace:Click here to update.}"
				di `"Please update the package from the GitHub repository and raise an issue if the update does not work at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
			}			
		}
		
		if "`network'" != "" {
			local internet "NaN"
		}
		else {
			local internet "No"
		}
        di as error "Error: Unable to access version information. Check internet connection."
		
		* Now check if the local version exist, use it if it does, otherwise, load it and save it.
		* (local data lives in the saved data directory recorded by the pointer)
		
		* The list of versions lives on the server
		if "`version'" == "list" {
			di as err "The list of versions cannot be retrieved without internet access."
			restore
			exit 498
		}

		* A pinned version is never replaced by another one. Had the requested
		* file been stored locally it would have been picked up above, so at
		* this point it is unavailable.
		if "`version'" != "" & "`version'" != "current" & `main_call' {
			if `save_specified' {
				di as err "save() requires internet access to download version `version'."
			}
			else {
				di as err "Version `version' is not stored locally and cannot be downloaded without internet access."
				if `"`datadir'"' != "" di as text `"Local data folder: `datadir'"'
			}
			restore
			exit 498
		}

		* Check if the dataset is saved locally
		local local_file ""
		local local_version ""
		if `"`datadir'"' != "" {
		    gmd_local_versions `"`datadir'"'
		    if "`r(latest)'" != "" {
		        local local_version "`r(latest)'"
		        local local_file "GMD_`r(latest)'.dta"
		    }
		}
		if `"`local_file'"' != "" {
		    cap confirm file `"`datadir'/`local_file'"'
		}
		else {
		    cap confirm file `"`datadir'/__gmd_none__.dta"'
		}
		
		* If it's saved locally, store its path in a local macro
		if _rc == 0 {
			di as text "Loading the local version (GMD_`local_version')."
			local saved_gmd "yes"
			local gmd_df `"`datadir'/`local_file'"'
			local selected_version "`local_version'"			
		}
		
		* If the dataset is not saved locally, restore and exit
		else {
			di as err "Local version not found"
			restore
			exit 498
		}
       
    }
    restore
    }

	if "`internet'" == "No" {
		
		* Active internet is required to load data from sources
		if "`sources'" == "load" | "`sources'" == "list" {
			di as err "You need access to the internet in order to fetch the sources list"
			di as err "If you have active internet access, specify the option network"  "{stata gmd, network(yes) :gmd, network(yes)}"
			exit 498
		}
		else if "`sources'" != "" {
			di as err "You need access to the internet in order to fetch the `sources' data"
			di as err "If you have active internet access, specify the option network"  "{stata gmd, network(yes) :gmd, network(yes)}"
			exit 498
		}
		
		* Active internet is required to load raw data
		if "`raw'" != "" {
			di as err "You need access to the internet in order to fetch the raw data"
			di as err "If you have active internet access, specify the option network"  "{stata gmd, network(yes) :gmd, network(yes)}"
			exit 498
		}
		
		* Active internet is required to cite sources
		if "`cite'" == "load" {
			di as err "You need access to the internet in order to load the sources to cite"
			di as err "If you have active internet access, specify the option network"  "{stata gmd, network(yes) :gmd, network(yes)}"
			exit 498
		}
		else if "`cite'" != "" {
			di as err "You need access to the internet in order to cite `cite'"
			di as err "If you have active internet access, specify the option network"  "{stata gmd, network(yes) :gmd, network(yes)}"
			exit 498
		}
	}


	
********************************************************************************
* Print option, GMD citation
* Printed here because it reports the data version resolved above: the version
* given in version(), otherwise the most recent one.
********************************************************************************
    if `print_gmd' {
        gmd_print_gmd "`selected_version'"
        exit
    }


********************************************************************************
* Cite option: Displays or loads BibTeX codes
********************************************************************************

    * Option 1: Load the full bibliography into memory
    if "`cite'" == "load" {
        preserve
        cap import delimited using "`gmd_root'/helpers/bib_dataframe.csv", clear varnames(1) encoding(utf-8)
        
        * If successful, commit changes (restore, not) and exit
        if _rc == 0 {
            restore, not
            gmd_unchanged
            exit
        }
        else {
            di `"Unable to import the list of sources to cite. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            restore
            exit 498
        }
    }  
    
    * Option 2: Display specific BibTeX code (e.g., gmd, cite(GMD))
    else if "`cite'" != "" {
        preserve
        
		* Open bibliography file 
		qui import delimited using "`gmd_root'/helpers/bib_dataframe.csv", clear varnames(1) encoding(utf-8)
        
		* Assert we are counting only one source
		local cite_count = wordcount("`cite'")
		if `cite_count' != 1 {
			di as err "Only one citation can be retrieved at a time"
			restore
			exit 498
		}
		
		* Assert the source exist 
		qui count if strlower(source) == strlower("`cite'") 
		if `r(N)' == 0 {
			di as err "Source '`cite'' does not exist."
			di as text "To load the list of sources to cite: " "{stata gmd, cite(load):gmd, cite(load)}"
            restore
            exit 498
		}

		* If yes, continue 
		else {
			* Only keep relevant source, write into local 
            qui keep if strlower(source) == strlower("`cite'")
            
            * Get the citation and store in a scalar to preserve quotes
            tempname cit_text tmp_line
            scalar `cit_text' = citation[1]
            local p = `cit_text'
            
            * Insert a pipe (|) before fields (comma followed by space and word=)
            local p = ustrregexra(`"`p'"', ",\s*([a-zA-Z0-9_]+\s*=)", "," + "|" + "  " + "$1")
            
            * The GMD entry also reports the data version in a note field: the
            * version given in version(), otherwise the most recent one. The
            * underscore is escaped so that the entry compiles in LaTeX. The
            * last field gets a comma so that the note can follow it.
            local note_line ""
            local cite_version "`selected_version'"
            if regexm("`version'", "^[0-9][0-9][0-9][0-9]_[0-9][0-9]$") local cite_version "`version'"
            if strlower("`cite'") == "gmd" & "`cite_version'" != "" & !ustrregexm(`"`p'"', "\bnote\s*=", 1) {
                local note_line = "  note = {Data version: " + subinstr("`cite_version'", "_", "\_", .) + "}"
                local p = ustrregexra(`"`p'"', ",?\s*\}\s*$", "," + "}")
            }
            
            * Insert a pipe (|) before the final closing bracket
            local p = ustrregexra(`"`p'"', "\}\s*$", "|" + "}")

            * Loop through the string, splitting by pipe (|) to print each field on a new line
            while `"`p'"' != "" {
                local pos = strpos(`"`p'"', "|")
                if `pos' == 0 {
                    * The data version goes last, just before the closing bracket
                    if `"`note_line'"' != "" noi di as text `"`note_line'"'
                    noi di as text `"`p'"'
                    local p ""
                }
                else {
                    * Use scalar to avoid quote issues in local expansion
                    scalar `tmp_line' = substr(`"`p'"', 1, `pos'-1)
                    noi di as text scalar(`tmp_line')
                    local p = substr(`"`p'"', `pos'+1, .)
                }
            }
            restore
            exit
        }		
    }

********************************************************************************
* Country helper: display the country list
* Handled before the data-loading branches so it never loads a dataset first.
********************************************************************************

    * Helper: Display country list
    if "`country'" == "list" {
        preserve
        cap use "`gmd_root'/helpers/countrylist.dta", clear
        if _rc != 0 {
            di `"Unable to access country list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            restore
            exit 498
        }
        keep countryname ISO3
        qui gen _namelen = strlen(countryname)
        qui su _namelen
        local cwidth = 12 + r(max)
        qui drop _namelen
        local old_linesize = c(linesize)
        if `cwidth' > `old_linesize' {
            qui set linesize `=min(`cwidth', 255)'
        }
        di as text _newline "Available countries:" _newline
        di as text "{hline `cwidth'}"
        di as text "ISO3 code" _col(12) "Country name"
        di as text "{hline `cwidth'}"
        qui count
        local total = r(N)
        forvalues i = 1/`total' {
            local iso3  = ISO3[`i']
            local cname = countryname[`i']
            di as text "`iso3'" _col(12) "`cname'"
        }
        di as text "{hline `cwidth'}"
        qui set linesize `old_linesize'
        restore
        exit
    }

********************************************************************************
* Country codes: check before any dataset is downloaded or loaded
* The codes typed in country() are compared with the country list on the
* server, so that a mistyped code stops the call before the data are fetched.
* The list is not versioned and describes the most recent release; earlier
* releases hold a few codes it lacks (e.g. MAF, UMI). The check is therefore
* made only for the most recent version and for sources(), whose files are not
* versioned either. In all other cases, and whenever the list cannot be read
* (no internet access, or a pinned version loaded from the local copy without
* the version check), nothing is rejected here and the check after loading,
* further below, decides.
********************************************************************************

    if "`country'" != "" & "`country'" != "list" & "`vars'" == "" & !inlist("`sources'", "list", "load") & !`skip_net' & "`internet'" == "" {

        * The version that will be loaded: without version(), a local copy is
        * used when there is one, and it may be older than the latest release
        local check_version "`selected_version'"
        if "`raw'`sources'" == "" & !`save_specified' & "`version'" == "" & `"`datadir'"' != "" {
            gmd_local_versions `"`datadir'"'
            if "`r(latest)'" != "" local check_version "`r(latest)'"
        }

        if "`sources'" != "" | ("`latest_version'" != "" & "`check_version'" == "`latest_version'") {
            local iso_typed = trim(itrim(upper(subinstr("`country'", ",", " ", .))))
            local known_iso ""
            preserve
            cap use ISO3 using "`gmd_root'/helpers/countrylist.dta", clear
            if _rc == 0 {
                cap levelsof ISO3, local(known_iso) clean
            }
            restore
            if "`known_iso'" != "" {
                local invalid_countries : list iso_typed - known_iso
                local invalid_countries : list uniq invalid_countries
                if "`invalid_countries'" != "" {
                    if wordcount("`invalid_countries'") == 1 {
                        di as err "`invalid_countries' is not a valid ISO3 code"
                    }
                    else {
                        di as err "`invalid_countries' are not valid ISO3 codes"
                    }
                    di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
                    exit 498
                }
            }
        }
    }

********************************************************************************
* DATA LOADING BRANCHES
* Crucial: These blocks are mutually exclusive (if/else if) to prevent overwriting.
* They load data but DO NOT EXIT, allowing flow to Country Filtering below.
********************************************************************************	
	
    * --- BRANCH 1: SOURCES (Load specific source data) ---
    if ("`sources'" == "load" | "`sources'" == "list"){
        if "`raw'" != "" di as err "Note: raw option is specified, but this is implicit when using the sources option."
        
        preserve 
        cap import delimited using "`gmd_root'/helpers/source_list.csv", clear varnames(1) encoding(utf-8) 
        
        if _rc == 0 {
            if "`sources'" == "load" {
                di as text "Imported the list of sources."
                restore, not
                gmd_unchanged
                exit 
            }
            else if "`sources'" == "list" {
                qui levelsof source_name, clean loc(sourceloc)
                foreach indsource in `sourceloc' {
                    di as text "`indsource'"
                }
                restore 
                exit
            }
        }
        else {
            di `"Unable to load source list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            restore
            exit 498
        }
		
		* Restore 
		restore 
    }
    
    * Load a specific source dataset (e.g. sources(IMF_IFS))
    else if  "`sources'" != "" {
        if "`raw'" != "" di as err "Note: raw option is specified, but this is implicit when using the sources option."
        
        local sources       = trim(itrim("`sources'"))
        local sources_num = wordcount("`sources'")
        
        * Enforce single source loading
        if `sources_num' > 1 {
            di as error "Warning: Please specify exactly one source."
            exit 498
        }

		* File name and variable prefix (these differ for CS<n>_<ISO3> sources)
		gmd_source_file `sources'
		local sources "`r(name)'"
		local src_file "`r(file)'"
		local src_prefix "`r(prefix)'"
        
        * The preserve stays active until the filters further below have
        * succeeded, so an error restores the user's original data.
        preserve
        cap use "`gmd_root'/clean/combined/`src_file'.dta", clear
		if _rc != 0 {
		
			* Check if the issue is the source name (lowercase for example)
			cap import delimited using "`gmd_root'/helpers/source_list.csv", clear varnames(1) encoding(utf-8) 
			if _rc != 0 {
				di `"Unable to access source list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
				restore
				exit 498
			}
			qui count if strlower(source_name) == strlower("`sources'")
			if `r(N)' != 1 {
				* Source doesn't exist 
				di as err "Invalid source name"
				di as text "To load the list of sources: " "{stata gmd, sources(load):gmd, sources(load)}"
				restore 
				exit 498
			}
			
			* Source exists, possibly under a different spelling
			local sources_typed "`sources'"
			qui levelsof source_name if strlower(source_name) == strlower("`sources'"), local(sources) clean
			if "`sources'" != "`sources_typed'" {
				gmd_source_file `sources'
				local src_file "`r(file)'"
				local src_prefix "`r(prefix)'"
			}
			cap use "`gmd_root'/clean/combined/`src_file'.dta", clear
			if _rc != 0 {
				di as err "Unable to load data for source '`sources''." 
				di as text "Please check your internet connection or report this issue."
				restore 
				exit 498
			}
        }
		
		* If user requested specific variables, keep only those + IDs
		if "`anything'" != "" {
			
			* A few sources name their variables with a prefix other than the
			* source name (e.g. BIS_CPI holds BIS_infl). Fall back to the prefix
			* the variables share.
			qui ds ISO3 year, not
			local srcvars `r(varlist)'
			local has_prefix = 0
			foreach v of local srcvars {
				if strpos(lower("`v'"), lower("`src_prefix'")) == 1 local has_prefix = 1
			}
			if !`has_prefix' {
				local common : word 1 of `srcvars'
				foreach v of local srcvars {
					while "`common'" != "" & strpos("`v'", "`common'") != 1 {
						local common = substr("`common'", 1, strlen("`common'") - 1)
					}
				}
				local src_prefix = substr("`common'", 1, strrpos("`common'", "_"))
			}
			
			gmd_resolve_vars `anything', prefix(`src_prefix')
			local resolved_vars "`r(resolved)'"
			local invalid_vars "`r(invalid)'"
			if "`invalid_vars'" != "" {
				qui ren `src_prefix'* *
				qui ds ISO3 year, not
				di as err "This source doesn't have data on `invalid_vars'. It has data on `r(varlist)'."
				restore
				exit 498
			}
			qui keep ISO3 year `resolved_vars'
		}
    }

    * --- BRANCH 2: VARS (Load variable definitions) ---
    else if "`vars'" == "load" {     
        preserve 
        cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to access variable list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            restore 
            exit 498
        }
        restore, not 
        gmd_unchanged
        exit
    }
    
    * Print list of variables
    else if "`vars'" == "list" {
        preserve 
        cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
        if _rc != 0 {
            di `"Unable to access variable list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
            restore 
            exit 498
        }
        
        * Formatting logic for table display
        * The label or definition prints in full in the LAST column; long ones wrap. The
        * header rule is sized to fit the current window.
        qui ds
        * The third column is the short variable label when the list on the
        * server carries one, and the full definition otherwise
        local thirdvar "definition"
        local thirdname "Definition"
        cap confirm string variable label, exact
        if _rc == 0 {
            local thirdvar "label"
            local thirdname "Label"
        }
        qui gen varlength  = strlen(variable)
        qui gen unitlength = strlen(units)
        qui gen deflength  = strlen(`thirdvar')
        qui su varlength
        local varcol = r(max) + 2
        qui su unitlength
        local unitcol = `varcol' + r(max) + 2
        qui su deflength
        local tablewidth = min(`unitcol' + r(max), c(linesize))

        di as text _newline "Available variables:" _newline
        di as text "{hline `tablewidth'}"
        di as text "Variable" _col(`varcol') "Units" _col(`unitcol') "`thirdname'"
        di as text "{hline `tablewidth'}"

        qui count
        local total = r(N)
        forvalues i = 1/`total' {
            local vname  = variable[`i']
            local vunits = units[`i']
            local vdesc  = `thirdvar'[`i']
            di as text "`vname'" _col(`varcol') "`vunits'" _col(`unitcol') "`vdesc'"
        }
        di as text "{hline `tablewidth'}"
        restore 
        exit                
    }
    
    * --- BRANCH 3: RAW (Load raw data: labelled .dta or CSV, see gmd_load_raw) ---
    else if "`raw'" != "" {
        if `word_count' != 1 {
            di as error "Warning: Please specify exactly one variable."
            exit 498
        }
        
        * The preserve stays active until the filters further below have
        * succeeded, so an error restores the user's original data.
        preserve  
        cap gmd_load_raw, root(`"`gmd_root'"') name(`anything') version(`selected_version')
        
        * If the import fails, look the variable up in the variable list: it may
        * be spelled with a different case, have no raw data, or not exist.
        if _rc != 0 {
            cap import delimited using "`gmd_root'/helpers/varlist.csv", clear varnames(1) encoding(utf-8)
            if _rc != 0 {
                di `"Unable to access variable list. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
                restore
                exit 498
            }
            qui levelsof variable if strlower(variable) == strlower("`anything'"), local(correct_var) clean
            if "`correct_var'" == "" {
                di as err "`anything' is not a valid variable code"
                di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
                restore
                exit 498
            }
            local rawrc = 1
            if "`correct_var'" != "`anything'" {
                local anything "`correct_var'"
                cap gmd_load_raw, root(`"`gmd_root'"') name(`anything') version(`selected_version')
                local rawrc = _rc
            }
            if `rawrc' != 0 {
                di as err "Variable `anything' does not have raw data in version `selected_version'."
                restore
                exit 498
            }
        }
		di as text "Loaded raw data on `anything'"
		
    }
	
	local check_id = strlower("`anything'")
	* Ensure the user did not specify identifying variables 
	if "`check_id'" == "iso3" | "`check_id'" == "year" | "`check_id'" == "id" | "`check_id'" == "countryname" {
		di as err "`anything' is an identifying variable loaded in the dataset, specify common variables"
		di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
		di as text "To load the list of variables: " "{stata gmd, vars(load):gmd, vars(load)}"
		exit 498
	}
	
	* Preserve (the raw and sources branches above already hold one)
	if "`raw'" == "" & "`sources'" == "" {
		preserve 
	}
	
	* Using the local version 
	if "`gmd_df'" == "" & "`raw'" == "" & "`sources'" == "" {
        * Load the data: save() persists locally; otherwise use the saved copy or download
        if `save_specified' {
            * save(): download the selected version and store it in the chosen folder
            local save_target `"`save_dir'"'
            if `"`save_target'"' == "" {
                local save_target `"`c(pwd)'"'
            }

            * The target folder must already exist
            local dir_exists = 0
            cap mata: st_local("dir_exists", strofreal(direxists(st_local("save_target"))))
            if "`dir_exists'" != "1" {
                di as err `"The folder does not exist: `save_target'"'
                di as text `"Provide a full path to an existing folder, e.g. save("/full/path")."'
                restore
                exit 498
            }

            * Store the absolute path: a relative one would change meaning after cd
            local here `"`c(pwd)'"'
            qui cd `"`save_target'"'
            local save_target `"`c(pwd)'"'
            qui cd `"`here'"'

            * Require replace before overwriting an existing file
            local target_file `"`save_target'/GMD_`selected_version'.dta"'
            cap confirm file `"`target_file'"'
            if _rc == 0 & `save_replace' == 0 {
                di as err `"File already exists: `target_file'"'
                di as text `"Add replace to overwrite, e.g. save("`save_target'", replace)."'
                restore
                exit 498
            }

            * Download the selected version
            cap qui use "`gmd_root'/distribute/GMD_`selected_version'.dta", clear
            if _rc != 0 {
                di `"Unable to load the data. Please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
                restore
                exit 498
            }

            * The stored copy states its version when it is opened with use
            label data "Global Macro Database, version `selected_version'"

            * Save it and record the directory in the pointer file
            qui save `"`target_file'"', replace
            cap mkdir "`c(sysdir_personal)'"
            tempname pf
            qui file open `pf' using "`pointer'", write replace text
            file write `pf' `"`save_target'"' _n
            file close `pf'
            di as text `"GMD `selected_version' saved to `save_target'."'
            local gmd_df `"`target_file'"'
            local saved_gmd "yes"
        }
        else if `"`datadir'"' != "" {
            * A data directory is remembered: load from it
            if "`version'" != "" {
                * User asked for a specific version (working directory first,
                * then the remembered folder)
                gmd_find_version `selected_version', dirs(`"`datadir'"' `"`pointerdir'"')
                local target_file `"`r(file)'"'
                if `"`target_file'"' != "" {
                    di as text "Loading the local version (GMD_`selected_version')."
                    qui use `"`target_file'"', clear
                    local saved_gmd "yes"
                    local gmd_df `"`target_file'"'
                }
                else {
                    di as text `"GMD_`selected_version'.dta not found in `datadir'. Downloading version `selected_version'."'
                    local do_download = 1
                }
            }
            else {
                * Default: load the most recent local version
                local local_version ""
                local local_file ""
                gmd_local_versions `"`datadir'"'
                if "`r(latest)'" != "" {
                    local local_version "`r(latest)'"
                    local local_file "GMD_`r(latest)'.dta"
                }
                local best = real(subinstr("`local_version'", "_", "", 1))
                if `"`local_file'"' != "" {
                    di as text "Loading the local version (GMD_`local_version')."
                    qui use `"`datadir'/`local_file'"', clear
                    local saved_gmd "yes"
                    local gmd_df `"`datadir'/`local_file'"'
                    local selected_version "`local_version'"
                    if "`latest_version'" != "" & !missing(`best') {
                        local latestnum = real(subinstr("`latest_version'", "_", "", 1))
                        if `latestnum' > `best' {
                            di as text "A newer version (GMD_`latest_version') is available."
                            di as text `"Update with: {stata gmd, save("`datadir'"):gmd, save("`datadir'")}"'
                        }
                    }
                }
                else {
                    di as text `"No local GMD data found in `datadir'. Downloading version `selected_version'."'
                    local do_download = 1
                }
            }
        }
        else {
            * No saved location: download without persisting
            local do_download = 1
        }
        * Download the main dataset when no local copy served the call. A call
        * for some countries or some variables first tries the subset files of
        * the release, which are much smaller (see gmd_load_split). When the
        * release has none, or they do not apply, the full file is downloaded.
        * income() needs income_group for every country, so it reads the full file.
        if "`do_download'" == "1" {
            if ("`anything'" != "" | "`country'" != "") & "`income'" == "" {
                local split_opts ""
                if "`country'" != "" local split_opts `"country(`country')"'
                cap gmd_load_split `anything', root(`"`gmd_root'"') version(`selected_version') `split_opts'
                if _rc == 0 & "`r(loaded)'" == "1" {
                    local split_loaded = 1
                    local split_kind "`r(kind)'"
                }
            }
            if !`split_loaded' {
                cap qui use "`gmd_root'/distribute/GMD_`selected_version'.dta", clear
                local load_rc = _rc
            }
        }
    }

	else if "`gmd_df'" != "" & "`raw'" == "" & "`sources'" == "" {
		qui use `"`gmd_df'"', clear 
	}

	* A failed download must not be mistaken for an invalid variable or country
	if "`load_rc'" != "" & "`load_rc'" != "0" {
		di as err "Unable to download GMD_`selected_version'.dta. Check your internet connection."
		di `"If the problem persists, please raise an issue at {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata"}."'
		exit 498
	}

	* --- Release stamp and data signature -------------------------------------
	* Releases may carry the version they belong to in _dta[gmd_version] and a
	* data signature (see help datasignature) set when the file was built. Both
	* are checked on the full file, before any filtering: a file that was renamed
	* or edited after its release must not pass as that release. Files without a
	* stamp or signature (older releases) are loaded as they are.
	local datasig ""
	local sig_verified = 0
	if "`raw'" == "" & "`sources'" == "" {
		local file_version : char _dta[gmd_version]
		if "`file_version'" != "" & "`file_version'" != "`selected_version'" {
			di as err "The file loaded as version `selected_version' identifies itself as version `file_version'."
			di as text `"It was probably renamed. Download it again with {cmd:gmd, version(`selected_version') save("folder", replace)}."'
			exit 498
		}
		* Subset files are not the signed release: its signature is neither
		* checked nor reported for them
		if `split_loaded' {
			cap datasignature clear
		}
		else {
			local file_sig : char _dta[datasignature_si]
			if "`file_sig'" != "" {
				cap datasignature confirm
				if _rc != 0 {
					di as err "Data signature mismatch: GMD_`selected_version' was modified after its release."
					di as text `"Download it again with {cmd:gmd, version(`selected_version') save("folder", replace)}."'
					exit 498
				}
				local sig_verified = 1
			}
			qui datasignature
			local datasig "`r(datasignature)'"
		}
	}

	* The preserve above stays active until every filter below has succeeded.
	* If a filter exits with an error, Stata restores the user's original data
	* automatically, as use would.
	
    * --- BRANCH 4: MAIN DATASET ---		
    * Only runs if country is not list AND no other data was loaded above
    if "`anything'" != "" & "`raw'" == "" & "`sources'" == "" {

        * Variable names are matched case-insensitively (ngdp loads nGDP) and
        * may contain wildcards (*_GDP). Abbreviations are not accepted.
        gmd_resolve_vars `anything'
        local invalid_vars "`r(invalid)'"
        local anything "`r(resolved)'"

        if "`invalid_vars'" != "" {
            local var_count = wordcount("`invalid_vars'")
            if `var_count' == 1 {
                di as err "`invalid_vars' is not a valid variable code"
            }
            else {
                di as err "`invalid_vars' are not valid variable codes"
            }
            di as text "To print the list of variables: " "{stata gmd, vars(list):gmd, vars(list)}"
            di as text "To load the list of variables: " "{stata gmd, vars(load):gmd, vars(load)}"
            exit 498
        }

        * Retain income_group so the income() filter can run below
        local keep_income ""
        if "`income'" != "" {
            cap confirm variable income_group, exact
            if _rc == 0 local keep_income "income_group"
        }
        qui keep ISO3 year id countryname `keep_income' `anything'

        * Keep observations after first year with data
        if "`anything'" != "" {
            qui egen valid_count = rownonmiss(`anything'), strok
            qui bysort ISO3 (year): drop if sum(valid_count) == 0
            qui drop valid_count
        }
    }

********************************************************************************
* Country option (filtering)
* Applies to whichever dataset is currently loaded in memory. The codes were
* already checked against the country list before loading when that was
* possible (see the pre-download check above); the checks here remain for the
* other cases and for countries without data in the loaded file.
********************************************************************************
    
    * Actual filtering 
    if "`country'" != "" {
        * Clean input string (remove commas, uppercase)
        local country = subinstr("`country'", ",", " ", .)
        local country = trim(itrim(upper("`country'")))
        local countries_num = wordcount("`country'")
        
        * Case: Single country
        if `countries_num' == 1 {
            qui count if ISO3 == "`country'"
            if `r(N)' == 0 {                    
                di as err "Country code is invalid or no data for this country in source."
				di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
                exit 498
            }
            else {
                qui keep if ISO3 == "`country'"
            }
        }
        * Case: Multiple countries
        else {
            qui gen keep_country = . 
            local invalid_countries ""
            foreach iso of local country {
                qui count if ISO3 == "`iso'"
                if r(N) == 0 {
                    local invalid_countries "`invalid_countries' `iso'"
                }
                else {
                    qui replace keep_country = 1 if ISO3 == "`iso'"
                }                   
            }
            
            * Check if we found any invalid codes
            local invalid_countries = trim(itrim(upper("`invalid_countries'")))
            if "`invalid_countries'" == "" {
                qui keep if keep_country == 1 
                drop keep_country
            }
            else {
				local iso_count = wordcount("`invalid_countries'")
				if `iso_count' == 1 {
					di as err "`invalid_countries' is not a valid ISO3 code"
				}
				else {
					di as err "`invalid_countries' are not valid ISO3 codes"
				}
				di as text "To print the list of countries: " "{stata gmd, country(list):gmd, country(list)}"
				qui keep if keep_country == 1 
				drop keep_country
                exit 498
            }
        }                    
    }

********************************************************************************
* Years option (post-load filtering)
* Keeps only the requested years from the loaded panel. Works on the main
* dataset and on raw data, both of which carry a year variable. The numlist is
* already expanded and validated by the syntax command, so bad input (e.g. a
* non-integer or a malformed range) is rejected before reaching this block.
********************************************************************************
    if "`years'" != "" {
        cap confirm variable year, exact
        if _rc != 0 {
            di as err "The years() option requires a year variable, which is not available for the loaded data."
            exit 498
        }

        * Build a keep flag by looping over the requested years
        qui gen byte keep_year = 0
        foreach yr of numlist `years' {
            qui replace keep_year = 1 if year == `yr'
        }

        qui count if keep_year == 1
        if r(N) == 0 {
            di as err "No observations found for the requested year(s): `years'."
            di as text "Load the data without the years() option to see which years are available."
            drop keep_year
            exit 498
        }
        qui keep if keep_year == 1
        qui drop keep_year
    }

********************************************************************************
* Income-group option (post-load filtering)
* Keeps only countries in the requested World Bank income group(s), read from
* the income_group variable carried by the main dataset. Values in the data are
* "High income", "Upper middle income", "Lower middle income" and "Low income".
********************************************************************************
    if "`income'" != "" {
        cap confirm variable income_group, exact
        if _rc != 0 {
            di as err "The income() option is only available for the main GMD dataset."
            di as text "It cannot be combined with raw or sources data, which carry no income group."
            exit 498
        }

        * Normalise the input: lowercase, collapse the known multi-word phrases
        * into single tokens, turn commas into spaces, then trim. After this each
        * word is a single token that can be mapped to a canonical group value.
        local inc_in = lower(`"`income'"')
        local inc_in : subinstr local inc_in "lower middle income" "lowermiddleincome", all
        local inc_in : subinstr local inc_in "upper middle income" "uppermiddleincome", all
        local inc_in : subinstr local inc_in "lower middle" "lowermiddleincome", all
        local inc_in : subinstr local inc_in "upper middle" "uppermiddleincome", all
        local inc_in : subinstr local inc_in "high income" "highincome", all
        local inc_in : subinstr local inc_in "low income" "lowincome", all
        local inc_in = subinstr(`"`inc_in'"', ",", " ", .)
        local inc_in = trim(itrim(`"`inc_in'"'))

        * Accept income_group stored as a string or as a value-labelled number
        local incvar "income_group"
        cap confirm string variable income_group
        if _rc != 0 {
            tempvar inc_str
            qui decode income_group, gen(`inc_str')
            local incvar "`inc_str'"
        }

        qui gen byte keep_income = 0
        local invalid_income ""
        foreach tok of local inc_in {
            local cval ""
            if inlist("`tok'", "highincome", "high", "h", "hic", "hi") {
                local cval "High income"
            }
            else if inlist("`tok'", "uppermiddleincome", "um", "umc", "umic", "umi", "upper") {
                local cval "Upper middle income"
            }
            else if inlist("`tok'", "lowermiddleincome", "lm", "lmc", "lmic", "lmi", "lower") {
                local cval "Lower middle income"
            }
            else if inlist("`tok'", "lowincome", "low", "l", "lic", "li") {
                local cval "Low income"
            }

            if "`cval'" != "" {
                qui replace keep_income = 1 if `incvar' == "`cval'"
            }
            else {
                local invalid_income "`invalid_income' `tok'"
            }
        }

        * Reject unrecognised income groups
        local invalid_income = trim(itrim("`invalid_income'"))
        if "`invalid_income'" != "" {
            di as err "Invalid income group(s): `invalid_income'"
            di as text "Valid groups: High income, Upper middle income, Lower middle income, Low income."
            di as text "Abbreviations are allowed, e.g. H, UM, LM, L (or HIC, UMC, LMC, LIC)."
            drop keep_income
            exit 498
        }

        qui count if keep_income == 1
        if r(N) == 0 {
            di as err "No observations found for the requested income group(s): `income'."
            drop keep_income
            exit 498
        }
        qui keep if keep_income == 1
        qui drop keep_income
        if "`incvar'" != "income_group" qui drop `incvar'

        * income_group is a helper column. Drop it when the user requested a
        * specific varlist so the result mirrors a plain variable selection.
        if "`anything'" != "" {
            cap drop income_group
        }
    }

********************************************************************************
* Display dataset descriptives
********************************************************************************
    
    * Drop variables that are completely missing in the filtered subset
    foreach v of varlist _all {
        qui count if !missing(`v')
        if r(N) == 0 {
            drop `v'
        }
    }
    qui describe
    
    * Dynamic variable count: Subtract identifiers from total count
    local n_vars = r(k)
    foreach v in ISO3 year id countryname {
        cap confirm variable `v', exact
        if _rc == 0 {
            local n_vars = `n_vars' - 1
        }
    }

    * If no data variables remain, warn user
    if `n_vars' <= 0 { 
        di as err "The database has no data on `anything' for `country'"
        exit 498
    }
    
    * Print Final Summary
    else {
        qui describe
        if r(N) > 0 {
            
            * Print GMD information and relevant papers to cite 
            di as text "Global Macro Database by Müller, Xu, Lehbib, and Chen (2025)"
            di as text `"Website: {browse "https://www.globalmacrodata.com"}"'
            di as text ""
            di as text "When using these data, please cite:"
            * (the links pass the loaded version, so the citation reports it)
            local cite_ver ""
            if "`selected_version'" != "" local cite_ver " version(`selected_version')"
            di as text "{stata gmd, cite(GMD)`cite_ver':[BibTeX code]} " `"{stata gmd, print(GMD)`cite_ver': [APA-style citation]}"'
            di as text ""
            di as text "When using the gmd Stata command, please further cite:"
            di as text "{stata gmd, cite(lehbib2025gmd):[BibTeX code]} " `"{stata gmd, print(Stata): [APA-style citation]}"'
            di as text ""
			if "`saved_gmd'" != "yes" & "`raw'" == "" & "`sources'" == "" {
				di as text `"To save the data locally for faster reloading, use: gmd, save("/full/folder/path")"'
			}
            * -------------------------------------------------

            * Logic for raw/sources data (may lack countryname/id)
            * (always report the version that was loaded, never the one typed)
            if "`sources'" != "" {
                di as text "Final dataset: `r(N)' observations of `n_vars' variables"
                di as text "Source: `sources' (latest available file; source data are not versioned)"
            }
            else if "`raw'" != "" {
                di as text "Final dataset: `r(N)' observations of `n_vars' variables"
                di as text "Version: `selected_version'"
            }
            
            * Logic for standard GMD data
            else {
                if `n_vars' > 1 di as text "Final dataset: `r(N)' observations for `n_vars' variables"
                else di as text "Final dataset: `r(N)' observations for `n_vars' variable"

                di as text "Version: `selected_version'"
                if `sig_verified' di as text "Data signature verified: `datasig'"
            }    
        }
    }

    * The signature describes the full release. Remove it from a filtered
    * result, where datasignature confirm could only report a change.
    if `sig_verified' {
        cap datasignature confirm
        if _rc != 0 qui datasignature clear
    }

    * Record the version in the data label, which use and describe display, so
    * the data state their version wherever they are saved or reopened. The
    * label holds for any subset. Source datasets are not versioned and keep
    * the label of their file.
    if "`sources'" == "" & "`selected_version'" != "" {
        if "`raw'" != "" label data "Global Macro Database raw data, version `selected_version'"
        else label data "Global Macro Database, version `selected_version'"
    }

    * Success: keep the loaded data and do not flag it as unsaved work
    restore, not
    gmd_unchanged

    * Stored results
    qui ds
    local datavars `r(varlist)'
    local idvars "ISO3 year id countryname"
    local datavars : list datavars - idvars
    return local varlist "`datavars'"
    return scalar N = _N
    return scalar k = c(k)
    if "`split_kind'" != "" return local subset "`split_kind'"
    if "`sources'" != "" {
        return local sources "`sources'"
    }
    else {
        return local version "`selected_version'"
        return local datasignature "`datasig'"
        return scalar verified = `sig_verified'
    }
    if "`raw'" == "" & "`sources'" == "" & "`saved_gmd'" == "yes" {
        return local filename `"`gmd_df'"'
    }
    if "`raw'" != "" | "`sources'" != "" | "`saved_gmd'" != "yes" | `save_specified' {
        return local origin "download"
    }
    else {
        return local origin "local"
    }

end

********************************************************************************
* Helper: load the raw data of one variable
* Releases after 2026_09 ship the per-variable raw data as .dta files whose
* variables are labelled; earlier releases are read from the CSV, which is a
* third of the size but cannot carry labels. The CSV is also the fallback when
* the .dta file is missing. Exits with a non-zero return code when neither
* file can be read.
********************************************************************************
program define gmd_load_raw
    syntax , root(string) name(string) version(string)
    if "`version'" > "2026_09" {
        cap use `"`root'/distribute/`name'_`version'.dta"', clear
        if _rc == 0 exit
    }
    import delimited using `"`root'/distribute/`name'_`version'.csv"', clear case(preserve) varnames(1) encoding(utf-8)
end

********************************************************************************
* Helper: load a subset of the main dataset from the split files of a release
* A release may ship, next to the full file, the folder distribute/<version>/
* with by_country/<ISO3>.dta (all variables for one country),
* by_variable/<variable>.dta (ISO3, year and the variable, from each country's
* first year with data) and countries.dta (ISO3, countryname, id); see
* split/split_gmd.do in the package repository, which builds them.
*   - a variable list: the variable files are merged on ISO3 and year and the
*     country names and ids are attached;
*   - countries only: the country files are appended.
* Both give exactly the rows and values the full file gives after gmd's own
* filters, which run afterwards as usual. Returns r(loaded) = 1 and r(kind)
* when the data in memory are ready. In every other case (no split files for
* that release, wildcards, a name that is not in the variable list, too many
* files to be worth it, an unexpected file layout) it returns r(loaded) = 0 and
* the caller downloads the full file. It never stops with an error. The data
* in memory are replaced either way: call it under preserve.
********************************************************************************
program define gmd_load_split, rclass
    syntax [anything], root(string) version(string) [country(string)]
    return scalar loaded = 0
    local base `"`root'/distribute/`version'"'

    * --- A variable list: merge the variable files ---
    if `"`anything'"' != "" {
        local nvars : word count `anything'
        if `nvars' > 20 exit
        if regexm(`"`anything'"', "[^A-Za-z0-9_ ]") exit

        * Resolve the names, whatever their case, against the variable list
        cap import delimited using `"`root'/helpers/varlist.csv"', clear varnames(1) encoding(utf-8)
        if _rc != 0 exit
        cap confirm string variable variables, exact
        if _rc != 0 exit
        local resolved ""
        foreach tok of local anything {
            qui levelsof variables if strlower(variables) == strlower("`tok'"), local(hit) clean
            local nhit : word count `hit'
            if `nhit' != 1 exit
            local resolved "`resolved' `hit'"
        }
        local resolved : list uniq resolved

        tempfile merged
        local first = 1
        foreach v of local resolved {
            cap use `"`base'/by_variable/`v'.dta"', clear
            if _rc != 0 exit
            local layout : char _dta[gmd_split]
            if "`layout'" != "1" exit
            foreach need in ISO3 year `v' {
                cap confirm variable `need', exact
                if _rc != 0 exit
            }
            keep ISO3 year `v'
            if !`first' {
                cap merge 1:1 ISO3 year using `merged', nogen
                if _rc != 0 exit
            }
            qui save `merged', replace
            local first = 0
        }

        * Attach country names and ids, and restore the column order of the full file
        cap use `"`base'/countries.dta"', clear
        if _rc != 0 exit
        local layout : char _dta[gmd_split]
        if "`layout'" != "1" exit
        foreach need in ISO3 countryname id {
            cap confirm variable `need', exact
            if _rc != 0 exit
        }
        local varorder : char _dta[gmd_varorder]
        cap merge 1:m ISO3 using `merged', assert(match master) keep(match) nogen
        if _rc != 0 exit
        qui ds
        local present `r(varlist)'
        local ordered : list varorder & present
        local rest : list present - ordered
        order `ordered' `rest'
        sort ISO3 year
        return scalar loaded = 1
        return local kind "by_variable"
        exit
    }

    * --- Countries only: append the country files ---
    local country = upper(subinstr(`"`country'"', ",", " ", .))
    local country : list uniq country
    local ncountries : word count `country'
    if `ncountries' == 0 | `ncountries' > 25 exit
    tempfile acc
    local first = 1
    foreach c of local country {
        if !regexm("`c'", "^[A-Z][A-Z][A-Z]$") exit
        cap use `"`base'/by_country/`c'.dta"', clear
        if _rc != 0 exit
        local layout : char _dta[gmd_split]
        if "`layout'" != "1" exit
        foreach need in ISO3 year {
            cap confirm variable `need', exact
            if _rc != 0 exit
        }
        qui count if ISO3 != "`c'"
        if r(N) != 0 | _N == 0 exit
        if !`first' {
            cap append using `acc'
            if _rc != 0 exit
        }
        qui save `acc', replace
        local first = 0
    }
    sort ISO3 year
    return scalar loaded = 1
    return local kind "by_country"
end

********************************************************************************
* Helper: print the APA-style citation of the GMD paper
* The data version follows the citation when one is known.
********************************************************************************
program define gmd_print_gmd
    args data_version
    local citation "Müller, K., Xu, C., Lehbib, M., & Chen, Z. (2025). The Global Macro Database: A New International Macroeconomic Dataset (NBER Working Paper No. 33714)."
    if "`data_version'" != "" local citation "`citation' Data version: `data_version'."
    di as text "`citation'"
end

********************************************************************************
* Helper: mark the data in memory as unchanged
* gmd builds the returned dataset with keep/drop/import, which sets c(changed).
* The result is a fresh load, not the user's own work, so a subsequent gmd call
* should not demand clear. Saving to a tempfile is the only way to reset the
* flag from within a program.
********************************************************************************
program define gmd_unchanged
    if _N == 0 exit
    tempfile gmd_tmp
    qui save "`gmd_tmp'"
end

********************************************************************************
* Helper: map a source name to its file name and variable prefix
* Country-specific sources are listed as CS<n>_<ISO3>, stored as <ISO3>_<n>.dta,
* and name their variables CS<n>_<variable>, for any number of digits in <n>
* (CS1_ARG -> ARG_1, CS10_ITA -> ITA_10). A name typed as the file name
* (ITA_10) keeps it and gets the prefix CS10_. All other sources use their own
* name for both. Returns r(name) (CS names upper-cased), r(file) and r(prefix).
********************************************************************************
program define gmd_source_file, rclass
    args name
    if regexm(upper("`name'"), "^CS([0-9]+)_([A-Z][A-Z][A-Z])$") {
        local slot = regexs(1)
        local iso = regexs(2)
        return local name "CS`slot'_`iso'"
        return local file "`iso'_`slot'"
        return local prefix "CS`slot'_"
    }
    else if regexm("`name'", "^[A-Z][A-Z][A-Z]_([0-9]+)$") {
        local slot = regexs(1)
        return local name "`name'"
        return local file "`name'"
        return local prefix "CS`slot'_"
    }
    else {
        return local name "`name'"
        return local file "`name'"
        return local prefix "`name'_"
    }
end

********************************************************************************
* Helper: resolve requested variable names against the data in memory
* Each name must match a variable exactly or up to case (ngdp -> nGDP); names
* containing * or ? are expanded as wildcards, also up to case. prefix() is prepended before
* matching (source datasets name their variables <source>_<variable>).
* Returns r(resolved) and r(invalid).
********************************************************************************
program define gmd_resolve_vars, rclass
    syntax anything [, prefix(string)]
    qui ds
    local allvars `r(varlist)'
    local resolved ""
    local invalid ""
    foreach tok of local anything {
        local found ""
        if regexm("`tok'", "[*?]") {
            foreach v of local allvars {
                if strmatch(lower("`v'"), lower("`prefix'`tok'")) {
                    local found "`found' `v'"
                }
            }
        }
        else {
            cap confirm variable `prefix'`tok', exact
            if _rc == 0 {
                local found "`prefix'`tok'"
            }
            else {
                foreach v of local allvars {
                    if lower("`v'") == lower("`prefix'`tok'") {
                        local found "`v'"
                        continue, break
                    }
                }
            }
        }
        if "`found'" == "" local invalid "`invalid' `tok'"
        else local resolved "`resolved' `found'"
    }
    local ids "ISO3 year id countryname"
    local resolved : list resolved - ids
    local resolved : list uniq resolved
    local invalid = trim("`invalid'")
    return local resolved "`resolved'"
    return local invalid "`invalid'"
end

********************************************************************************
* Helper: list the GMD versions stored in a folder
* Only files named exactly GMD_YYYY_MM.dta count, so backups or renamed copies
* (GMD_backup.dta, GMD_2025_09_old.dta) are never taken for a release.
* Returns r(versions) (oldest first) and r(latest).
********************************************************************************
program define gmd_local_versions, rclass
    args dir
    if `"`dir'"' == "" exit
    local files : dir `"`dir'"' files "GMD_*.dta"
    local versions ""
    foreach f of local files {
        if regexm(`"`f'"', "^GMD_([0-9][0-9][0-9][0-9]_(0[1-9]|1[0-2]))[.]dta$") {
            local versions "`versions' `=regexs(1)'"
        }
    }
    local versions : list sort versions
    local n : word count `versions'
    return local versions "`versions'"
    if `n' > 0 {
        local latest : word `n' of `versions'
        return local latest "`latest'"
    }
end

********************************************************************************
* Helper: find GMD_<version>.dta in the first folder that holds it
* Returns r(file), the full path, or nothing.
********************************************************************************
program define gmd_find_version, rclass
    syntax anything(name=ver) [, dirs(string asis)]
    foreach d of local dirs {
        if `"`d'"' == "" continue
        cap confirm file `"`d'/GMD_`ver'.dta"'
        if _rc == 0 {
            return local file `"`d'/GMD_`ver'.dta"'
            exit
        }
    }
end

********************************************************************************
* Helper: is the published package version newer than the installed one?
* Versions are compared numerically (2.10.0 > 2.9.0), so a development copy
* ahead of the published package is never told to update to an older release.
********************************************************************************
program define gmd_newer, rclass
    args published installed
    foreach v in published installed {
        local parts = subinstr("``v''", ".", " ", .)
        tokenize `parts'
        local `v'_num = real("`1'") * 1e6 + real("0`2'") * 1e3 + real("0`3'")
    }
    return scalar newer = (!missing(`published_num') & `published_num' > `installed_num')
end
