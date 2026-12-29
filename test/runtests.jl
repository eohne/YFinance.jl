if isdefined(Base, :get_extension)
    using TimeSeries, TSFrames
end
using YFinance, Dates
using Test

# Fetch the crumb once, patiently, before any testset needs it. Every crumb-dependent
# function reuses it for the rest of the session, so this stops a single rate limit
# from taking down three testsets in a row. If it cannot be had even then, carry on
# rather than abort: the testsets that do not need a crumb should still run.
try
    _set_cookies_and_crumb(retries=4)
catch e
    @warn "Could not retrieve a crumb up front. Crumb-dependent testsets are likely to fail." exception=e
end

@testset "YFinance" begin
    @testset "Get Prices" begin
        ta = get_valid_symbols(["aapl","amd","adsflajsldf"])
        @test ta==["aapl","amd"]

        ta=YFinance._date_to_unix("2000-01-01")
        @test ta==946684800
        ta=YFinance._date_to_unix(Date(200,1,1))
        @test ta==-55855785600
        ta=YFinance._date_to_unix(DateTime(200,1,1))
        @test ta==-55855785600
        ta = get_prices("aapl",interval="1m", range="18d")
        @test !isempty(ta)
        sleep(2)
        ta = get_prices("ADANIENT.NS",startdt ="2014-10-06" , enddt = "2024-10-06")
        @test length(ta["timestamp"]) > 100
        if isdefined(Base, :get_extension)
            @test typeof(sink_prices_to(TimeArray,ta)) <: TimeArray
            @test typeof(sink_prices_to(TSFrame,ta)) <: TSFrame
        end
    end
    @testset "Dividends and Splits" begin
        sleep(2)
        ta = get_prices("GOOGL",interval="1d",startdt="2022-01-01",enddt="2023-01-01",exchange_local_time=true,divsplits=true)
        @test haskey(ta, "div")
        @test haskey(ta, "split_ratio")
        @test isequal(maximum(ta["split_ratio"]), 20)
        @test isequal(length(ta["timestamp"]), length(ta["div"]))
        @test isequal(length(ta["timestamp"]), length(ta["split_ratio"]))
        
    end
    @testset "Fundamental Data" begin
        sleep(2)
        ta = get_Fundamental("AAPL","income_statement","annual",Dates.today() - Year(5),Dates.today())
        # (Apple's InterestExpense ends at FY2023). Every income statement has NetIncome.
        @test !isempty(ta["timestamp"])
        @test in("NetIncome",keys(ta))
        @test !isempty(ta["NetIncome"])
    end
    @testset "Get Options" begin
        sleep(2)
        ta = get_Options("AAPL")
        @test in("calls", keys(ta))
        @test length(ta["calls"]["strike"]) > 1
    end
    @testset "Get Options by expiration date" begin
        sleep(2)
        # Find a future date that is not a holiday
        d = today() + Day(1)
        ta = get_Options("AAPL", expiration_date=d)
        while isempty(ta["calls"]["expiration"]) && d < today() + Month(1)
            sleep(2)
            d += Day(1)
            ta = get_Options("AAPL", expiration_date=d)
        end
        @test d in ta["calls"]["expiration"]
    end
    # ESG endpoint seems to have been removed
    # @testset "Get ESG" begin
    #     ta = get_ESG("AAPL")
    #     @test in("score",keys(ta))
    #     @test length(ta["score"]["timestamp"]) > 0
    # end
    @testset "Get QuoteSummary Items" begin
        sleep(2)
        ta = get_quoteSummary("AAPL")
        @test in(:price,keys(ta))

        @test haskey(get_calendar_events(ta),"earnings_dates")

        @test haskey(get_earnings_estimates(ta),"estimate")

        @test haskey(get_eps(ta),"estimate")

        @test haskey(get_insider_holders(ta),"name")

        @test haskey(get_insider_transactions(ta),"filerName")

        @test haskey(get_institutional_ownership(ta),"organization")

        @test haskey(get_major_holders_breakdown(ta),"institutionsCount")

        @test haskey(get_recommendation_trend(ta),"strongbuy")

        @test haskey(get_summary_detail(ta),"tradeable")

        @test haskey(get_sector_industry(ta),"sector")

        @test haskey(get_upgrade_downgrade_history(ta),"firm")
    end

    @testset "All Symbols" begin
        # Test case insensitivity
        sleep(2)
        @test length(get_all_symbols("nySE")) == length(get_all_symbols("NYSE"))

        # Test if the market is supported
        @test_throws ArgumentError get_all_symbols("wrong")

        @test isa(get_all_symbols("NASDAQ"), Vector{String})

        @test length(get_all_symbols("AMEX")) > 100

        @test length(get_all_symbols("NYSE")) > 1000

        # Every supported market returns a non-empty, duplicate-free list
        for m in YFinance.MARKETS
            sleep(1)
            syms = get_all_symbols(m)
            @test !isempty(syms)
            @test length(unique(syms)) == length(syms)
            @test !any(isempty, syms)
        end

        # The `yahoo` keyword only rewrites symbols, it never adds/drops rows
        sleep(1)
        @test length(get_all_symbols("NYSE"; yahoo=false)) == length(get_all_symbols("NYSE"))

        # Raw symbols carry the exchange's reserved markers, Yahoo symbols do not
        raw = get_all_symbols("NYSE"; yahoo=false)
        @test any(s -> occursin('.', s), raw)
        @test !any(s -> any(c -> c in ('.', '=', '+', '^'), s), get_all_symbols("NYSE"))

        # Symbol translation to Yahoo's convention
        @test YFinance._to_yahoo("BRK.A") == "BRK-A"      # share class
        @test YFinance._to_yahoo("ABR-D") == "ABR-PD"     # preferred
        @test YFinance._to_yahoo("AAC=") == "AAC-UN"      # unit
        @test YFinance._to_yahoo("ACHR+") == "ACHR-WT"    # warrant
        @test YFinance._to_yahoo("JACS^") == "JACS-RI"    # right
        @test YFinance._to_yahoo("NE+A") == "NE-WTA"      # warrant with a series
        @test YFinance._to_yahoo("AAPL") == "AAPL"        # untouched
    end
    @testset "Search_Symbol" begin        
        ta = get_symbols("micro")
        @test typeof(ta) <: YahooSearch
        @test length(ta) >0 
        @test typeof(ta[1]) <: YahooSearchItem
        @test typeof(ta[1].symbol) <: String
        @test isnothing(show(ta));
    end

    @testset "News_Search" begin        
        sleep(2)
        ta = search_news("MSFT")
        @test typeof(ta) <: YahooNews
        @test length(ta) >0 
        @test typeof(ta[1]) <: NewsItem
        @test typeof(ta[1].title) <: String

        @test size(titles(ta),1) > 0 
        @test typeof(titles(ta)[1]) <: String 

        @test size(links(ta),1) > 0 
        @test typeof(links(ta)[1]) <: String 
        @test size(timestamps(ta),1) > 0  
        @test typeof(timestamps(ta)[1]) <: DateTime 
    end

    @testset "Create Proxy" begin
        @test isnothing(_PROXY_SETTINGS.proxy)
        @test typeof(_PROXY_SETTINGS.auth) <:Dict
        @test isempty(_PROXY_SETTINGS.auth) 
        create_proxy_settings("someproxy","username123","pw123")
        @test _PROXY_SETTINGS.proxy=="someproxy"
        @test typeof(_PROXY_SETTINGS.auth) <:Dict
        @test typeof(_PROXY_SETTINGS.auth["Proxy-Authorization"]) <: String
        @test _PROXY_SETTINGS.auth["Proxy-Authorization"]=="Basic dXNlcm5hbWUxMjM6cHcxMjM="
        clear_proxy_settings()
        @test isnothing(_PROXY_SETTINGS.proxy)
        @test typeof(_PROXY_SETTINGS.auth) <:Dict
        @test isempty(_PROXY_SETTINGS.auth)
    end
end
