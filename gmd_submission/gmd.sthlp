{smcl}
{* *! version 2.1.0 01dec2026}{...}
{vieweralsosee "" "--"}{...}
{viewerjumpto "Syntax" "gmd##syntax"}{...}
{viewerjumpto "Description" "gmd##description"}{...}
{viewerjumpto "Options" "gmd##options"}{...}
{viewerjumpto "Downloads, versions, and internet access" "gmd##storage"}{...}
{viewerjumpto "Examples" "gmd##examples"}{...}
{viewerjumpto "Stored results" "gmd##results"}{...}
{title:Title}

{phang}
{bf:gmd} {hline 2} Download the Global Macro Database and the underlying raw data, with version control

{marker syntax}{...}
{title:Syntax}

{p 8 17 2}
{cmdab:gmd} [{it:varlist}] [{cmd:,} {cmdab:ve:rsion(}{it:YYYY_MM|current|list}{cmd:)} {cmdab:cou:ntry(}{it:string|list}{cmd:)} {cmdab:y:ears(}{it:numlist}{cmd:)} {cmdab:inc:ome(}{it:string}{cmd:)} {cmdab:r:aw} {cmd:vars(list)} {cmdab:s:ources(}{it:string|list}{cmd:)} {cmd:cite(}{it:string}{cmd:)} {cmd:print(}{it:string}{cmd:)} {cmd:clear}]

{marker description}{...}
{title:Description}

{pstd}
This command downloads and loads the Global Macro Database (GMD), the
world's most comprehensive repository of macroeconomic statistics. Users
can specify which version to load, which variables to keep, and filter for
specific countries, years, and income groups. Users can also download the underlying data, which means easy
access to hundreds of cleaned data sources from the original providers. The dataset is
updated quarterly, with occasional patches; versions follow the naming
convention YYYY_MM. Like {cmd:use}, the command refuses to replace unsaved
data in memory unless the {cmd:clear} option is specified.

{pstd}
The data are downloaded on every call and nothing is written to disk. To
keep a copy, save the loaded data with Stata's {cmd:save}; the data label
records the version. See
{help gmd##storage:Downloads, versions, and internet access} below.

{pstd}
For a summary of what changed between data versions, see the release notes at
{browse "https://www.globalmacrodata.com/data#release-notes"}.

{pstd}
When a {it:varlist} is specified, the command drops, for each country, the
years before the first year in which any of the specified variables is
available. Later years in which all specified variables are missing are
kept, so the panel has no internal gaps. Variables that are
entirely missing in the returned sample (for example a series that does not
exist for the requested country) are dropped as well, so check
{cmd:r(varlist)} if later code relies on a particular variable being present.

{pstd}
Variable names in {it:varlist} are matched without regard to case
({cmd:gmd ngdp} loads {cmd:nGDP}) and may contain the wildcards {cmd:*} and
{cmd:?} ({cmd:gmd *_GDP}). Abbreviations are not accepted. The names are
checked against the list of variables before any data are downloaded, so a
mistyped name stops the command at once; {cmd:gmd, vars(list)} prints the
valid names. Each variable with forecasts has a flag named
{cmd:forecast_}{it:varname}, equal to 1 where the value is a forecast; request
it by name, e.g. {cmd:gmd nGDP forecast_nGDP}. A flag follows the rows of its
variable. The keywords
{cmd:list} and {cmd:current}, as well as source names and ISO3
codes, are likewise case-insensitive.

{marker options}{...}
{title:Options}

{phang}
{cmd:version(}{it:YYYY_MM|current|list}{cmd:)} specifies which version of the dataset to load (e.g., 2025_03).
The GMD is released on a quarterly basis.
Specifying a version allows for reproducibility of empirical results; the
loaded version is always printed at the end of the output.
Type {cmd:version(current)} to load the most recent version explicitly; the output and {cmd:r(version)} then show the version this resolved to.
To see a list of all available historical versions, type {cmd:gmd, version(list)}.
For a summary of changes between versions, see {browse "https://www.globalmacrodata.com/data#release-notes":the release notes}.
{p_end}

{phang}
{cmd:country(}{it:string|list}{cmd:)} filters the data to only include one or several countries, as specified using ISO3 codes 
(e.g., USA, GBR). Case-insensitive. To see a list of all ISO3 codes, type {cmd:gmd, country(list)}.
The codes are checked against that list before any data are downloaded, for every version, so a mistyped code stops the command at once. The list describes the most recent version; a few territories that only earlier versions contain (MAF, UMI, BES, MYT, TKL) are therefore not accepted. When the list cannot be reached, the codes are checked after the data are loaded.{p_end}

{phang}
{cmd:years(}{it:numlist}{cmd:)} restricts the loaded data to the specified years. Accepts any Stata {it:numlist}, for example {cmd:years(2000/2020)}, {cmd:years(1990 2000 2010)}, or {cmd:years(2000/2020 2025)}. The filter is applied in memory to the loaded panel after the data and any country selection. It works with the main dataset and with {cmd:raw} data.{p_end}

{phang}
{cmd:income(}{it:string}{cmd:)} keeps only countries in the requested World Bank income group(s): {cmd:High income}, {cmd:Upper middle income}, {cmd:Lower middle income}, or {cmd:Low income}. Matching is case-insensitive and common abbreviations are accepted (e.g. {cmd:H}, {cmd:UM}, {cmd:LM}, {cmd:L}, or {cmd:HIC}, {cmd:UMC}, {cmd:LMC}, {cmd:LIC}). Separate several groups with spaces or commas, e.g. {cmd:income(High income, Upper middle income)} or {cmd:income(H UM)}. The groups are checked before any data are downloaded. This option is only available for the main dataset (the income classification is not present in {cmd:raw} or {cmd:sources()} data).{p_end}

{phang}
{cmd:raw} loads all raw data sources for a single specified variable. Requires specifying exactly one variable in {it:varlist}.
For releases after 2026_09 the raw data are read from a Stata file whose variables are labelled; for earlier releases they are read from a CSV file and carry no variable labels.
This option is implicit when using {cmd:sources()}.{p_end}

{phang}
{cmd:vars(list)} prints the list of available variables: each variable with its units and its label (its full definition, as long as the list on the server has no labels).{p_end}

{phang}
{cmd:sources(}{it:string|list}{cmd:)} loads cleaned raw data for a specific source (e.g., IMF_IFS). Requires specifying exactly one source name. 
Type {cmd:gmd, sources(list)} to see the list of sources.
You can specify a {it:varlist} with this option to load only specific variables from that source, and {cmd:country()} to keep only some countries.
Source datasets are not archived by version: {cmd:sources()} always returns the latest available file and cannot be combined with {cmd:version()}.
To obtain the source values that entered a given release, use {cmd:raw} with {cmd:version()}, e.g. {cmd:gmd nGDP, raw version(2025_09)}, which returns one column per source for that variable.{p_end}

{phang}
{cmd:cite(}{it:string}{cmd:)} generates BibTeX citations for a specific source key, which can be easily copy-pasted.
The citation keys are the source names printed by {cmd:gmd, sources(list)}.
The entry for the database itself, {cmd:gmd, cite(GMD)}, has a {cmd:note} field with the data version: the version given in {cmd:version()}, e.g. {cmd:gmd, cite(GMD) version(2025_09)}, and otherwise the most recent version.{p_end}

{phang}
{cmd:print(}{it:GMD|Stata}{cmd:)} displays APA and BibTeX style citations for the {cmd:GMD} database or the {cmd:gmd} Stata command. This is primarily used by the command's interactive links.
{cmd:print(GMD)} ends with the data version, chosen as in {cmd:cite(GMD)}; without internet access the citation is printed without it.{p_end}

{phang}
{cmd:clear} permits replacing the data currently in memory. Like Stata's own {cmd:use}, {cmd:gmd} refuses to load data when there are unsaved changes in memory; specify {cmd:clear} to proceed and discard them. Data returned by {cmd:gmd} itself is not counted as unsaved work, so consecutive {cmd:gmd} calls do not need {cmd:clear}. Display-only calls such as {cmd:gmd, vars(list)} never touch the data in memory.{p_end}

{marker storage}{...}
{title:Downloads, versions, and internet access}

{pstd}
{bf:Nothing is stored.} {cmd:gmd} downloads the data on every call and writes
nothing to disk. To keep a copy, type {cmd:save} after loading, e.g.
{cmd:save "gmd_2025_09.dta"}, and open it later with {cmd:use}. The data label
records the version (see {help gmd##results:Stored results}), so the copy
states which version it holds. For a reproducible project, pin the version in
every call, e.g. {cmd:gmd nGDP pop, version(2025_09)}.

{pstd}
{bf:What is downloaded.} {cmd:gmd} downloads only what the call needs,
provided the release offers split files: a call with a variable list
downloads one small file per variable, and a call with {cmd:country()} alone
downloads one file per country. The result is the same as from the full
file, and {cmd:r(subset)} reports which files were used. The full file is
downloaded when the call has neither a variable list nor {cmd:country()};
when it uses {cmd:income()}, wildcards, more than 20 variables, or
{cmd:country()} alone with more than 25 countries; and for releases without
split files.

{pstd}
{bf:Internet access.} Every call needs internet access: {cmd:gmd} first
fetches the list of available versions, to validate {cmd:version()} and to
check for updates of the package, and then reads the data or the helper
files from the GMD server. Without internet access it stops with an error;
only {cmd:print()} still works.

{marker examples}{...}
{title:Examples}

{phang}1. Load the latest full dataset:{p_end}
{phang2}{cmd:. gmd}

{phang}2. Load two variables and keep a copy; the data label of the copy records the version:{p_end}
{phang2}{cmd:. gmd nGDP pop}{p_end}
{phang2}{cmd:. save "mydata.dta"}

{phang}3. Load specific variables (e.g., Nominal GDP and Population):{p_end}
{phang2}{cmd:. gmd nGDP pop}

{phang}4. Load data for a specific country (e.g., Singapore):{p_end}
{phang2}{cmd:. gmd, country(SGP)}

{phang}5. Load a specific vintage (e.g., September 2025) for reproducibility:{p_end}
{phang2}{cmd:. gmd, version(2025_09)}

{phang}6. Access raw data for a specific variable:{p_end}
{phang2}{cmd:. gmd nGDP, raw}

{phang}7. Access data from a specific source (e.g., IMF World Economic Outlook):{p_end}
{phang2}{cmd:. gmd, sources(IMF_WEO)}

{phang}8. Restrict to a range of years (e.g., 2000 to 2020):{p_end}
{phang2}{cmd:. gmd nGDP, years(2000/2020)}

{phang}9. Keep only high-income countries:{p_end}
{phang2}{cmd:. gmd nGDP, income("High income")}

{phang}10. Combine filters: upper- and lower-middle-income countries since 2010:{p_end}
{phang2}{cmd:. gmd nGDP pop, income(UM LM) years(2010/2024)}

{marker results}{...}
{title:Stored results}

{pstd}
When {cmd:gmd} loads data into memory (the main dataset, {cmd:raw}, or
{cmd:sources()}), it stores the following in {cmd:r()}:

{synoptset 16 tabbed}{...}
{p2col 5 16 20 2: Scalars}{p_end}
{synopt:{cmd:r(N)}}number of observations{p_end}
{synopt:{cmd:r(k)}}number of variables{p_end}

{p2col 5 16 20 2: Macros}{p_end}
{synopt:{cmd:r(version)}}data version that was loaded, as {it:YYYY_MM} (main dataset and {cmd:raw}){p_end}
{synopt:{cmd:r(sources)}}name of the source that was loaded ({cmd:sources()} only){p_end}
{synopt:{cmd:r(varlist)}}variables in memory other than {cmd:ISO3}, {cmd:year}, {cmd:id}, and {cmd:countryname}{p_end}
{synopt:{cmd:r(subset)}}{cmd:by_variable} or {cmd:by_country} if the data were downloaded from the split files of a release (see {help gmd##storage:above}); not returned otherwise{p_end}
{p2colreset}{...}

{pstd}
A do-file can use these to guard against loading the wrong vintage, e.g.
{cmd:assert "`r(version)'" == "2025_09"}.

{pstd}
{bf:Version label.} The loaded data carry their version in the data label, e.g.
{cmd:Global Macro Database, version 2025_09}. Stata shows this label when the
data are described with {cmd:describe} and whenever a saved copy is opened
with {cmd:use}, so a file saved from {cmd:gmd} output, under any name and after
any filtering, still states the version it came from. Data loaded with
{cmd:raw} are labelled
{cmd:Global Macro Database raw data, version} {it:YYYY_MM}; source datasets
keep the label of their file.

{title:Authors}

{pstd}
Mohamed Lehbib{break}
National University of Singapore{break}
Email: {browse "mailto:lehbib@u.nus.edu":lehbib@u.nus.edu}{break}

{pstd}
Karsten Müller{break}
National University of Singapore{break}
Email: {browse "mailto:kmueller@nus.edu.sg":kmueller@nus.edu.sg}{break}
Website: {browse "https://www.karstenmueller.com"} 

{title:Documentation}

{pstd}
You can find the {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata/blob/main/Global_Macro_Database_Stata.pdf":paper} describing the package in detail in this repository.

{pstd}
You can find the {browse "https://gmd-releases.s3.ap-southeast-2.amazonaws.com/data/distribute/GMD_TA.pdf":Technical Appendix} on the official {browse "https://www.globalmacrodata.com":website}.

{pstd}
Please visit this {browse "https://github.com/KMueller-Lab/Global-Macro-Database":repository} to access the GMD source code.

{pstd}
Please visit this {browse "https://github.com/KMueller-Lab/Global-Macro-Database-Stata":repository} to access the Stata package source code.

{pstd}
Please contact {browse "mailto:lehbib@u.nus.edu":lehbib@u.nus.edu} if you have any questions or suggestions.

{title:Citation}

{pstd}
When using the Global Macro Database, please cite the following NBER Working Paper:

{pstd}
Müller, K., Xu, C., Lehbib, M., & Chen, Z. (2025). The Global Macro Database: A New International Macroeconomic Dataset (NBER Working Paper No. 33714).

{pstd}
BibTeX:

{phang}
{cmd:@techreport{c -(}mueller2025global,}{break}
{cmd:    title = {c -(}{c -(}The Global Macro Database: A New International Macroeconomic Dataset{c )-}{c )-},}{break}
{cmd:    author = {c -(}M{c -(}\"u{c )-}ller, Karsten and Xu, Chenzi and Lehbib, Mohamed and Chen, Ziliang{c )-},}{break}
{cmd:    institution = {c -(}National Bureau of Economic Research{c )-},}{break}
{cmd:    type = "Working Paper",}{break}
{cmd:    series = "Working Paper Series",}{break}
{cmd:    number = "33714",}{break}
{cmd:    year = "2025",}{break}
{cmd:    month = "April",}{break}
{cmd:    doi = {c -(}10.3386/w33714{c )-},}{break}
{cmd:    URL = "http://www.nber.org/papers/w33714",}{break}
{cmd:{c )-}}

{pstd}
If you use this Stata command, please additionally cite:

{pstd}
Lehbib, M. & Müller, K. (2025). gmd: The Easy Way to Access the World's Most Comprehensive Macroeconomic Database. Working Paper.

{pstd}
BibTeX:

{phang}
{cmd:@techreport{c -(}lehbib2025gmd,}{break}
{cmd:    title = {c -(}{c -(}GMD: The Easy Way to Access the World's Most Comprehensive Macroeconomic Database{c )-}{c )-},}{break}
{cmd:    author = {c -(}Mohamed Lehbib and Karsten M{c -(}\"u{c )-}ller{c )-},}{break}
{cmd:    year = {c -(}2025{c )-},}{break}
{cmd:    type = {c -(}Working Paper{c )-}}{break}
{cmd:{c )-}}

{title:License & Terms of Use}

{pstd}
The data is available for {bf:non-commercial use only}. By using this package, you agree to the terms of use outlined on the {browse "https://www.globalmacrodata.com":GMD website}.

{pstd}
For license enquiries, please email {browse "mailto:kmueller@globalmacrodata.com":kmueller@globalmacrodata.com}.

{title:Version}

{pstd}
This is version 2.1.0 of {cmd:gmd}.
{p_end}