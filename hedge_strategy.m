
function [hedgePositions, hedgeOrders, hedgeGreeks, diagnostics] = ...
    hedge_strategy(marketData, modelData, portfolioData, parameters, plotResults)

% HEDGE_STRATEGY
% -------------------------------------------------------------------------
% PURPOSE:
%   Computes the theoretical and executable hedge for a two-period
%   commodity basket collar written on April and May futures contracts.
%
%   The function performs the complete hedging workflow:
%       1. Validates market, model and portfolio inputs.
%       2. Identifies the active fixing components and eligible instruments.
%       3. Selects liquid hedge options for each active futures contract.
%       4. Prices the put and call components of the basket collar.
%       5. Computes the structure's Delta and Vega exposures using
%          central finite differences.
%       6. Constructs and solves the hedge Greek system to determine
%          the theoretical target hedge quantities.
%       7. Converts target positions into executable futures and option
%          orders, accounting for existing positions and contract changes.
%       8. Estimates bid-ask transaction costs.
%       9. Produces hedge risk, execution and model diagnostics.
%
%   A separate terminal-valuation procedure is activated when no future
%   fixing components remain. In this case, the collar payoff is computed
%   directly from the realized fixing observations and all remaining
%   hedge positions are liquidated.
%
% SYNTAX:
%   [hedgePositions, hedgeOrders, hedgeGreeks, diagnostics] = ...
%       hedge_strategy(marketData, modelData, portfolioData)
%
%   [hedgePositions, hedgeOrders, hedgeGreeks, diagnostics] = ...
%       hedge_strategy(marketData, modelData, portfolioData, parameters)
%
%   [hedgePositions, hedgeOrders, hedgeGreeks, diagnostics] = ...
%       hedge_strategy(marketData, modelData, portfolioData, ...
%                      parameters, plotResults)
%
% INPUTS:
%
%   marketData : struct
%       Contains the market observations required for pricing and
%       execution.
%
%       Required field:
%           options : table
%               Option market data. Must contain observations for the
%               valuation date and the relevant futures contracts.
%               The implementation requires the following information:
%                   - date
%                   - future_contract_code
%                   - option_ticker
%                   - option_bid
%                   - option_ask
%                   - strike
%                   - option_type
%                   - time_to_expiry_days
%                   - underlying_settlement
%                   - underlying_bid
%                   - underlying_ask
%
%       Optional fields:
%           futureApr, futureMay
%               Futures settlement prices for the April and May contracts.
%
%           futureAprBid, futureAprAsk
%           futureMayBid, futureMayAsk
%               Futures bid-ask quotes.
%
%       When the dedicated futures price or quote fields are unavailable,
%       the function retrieves the corresponding information from the
%       option market-data table, provided that exactly one valid
%       underlying observation is available.
%
%   modelData : struct
%       Contains the parameters required by the basket pricing model.
%
%       Required fields:
%           pApr : vector
%               Model parameter vector associated with the April fixing
%               component, passed to basketPricer.
%
%           pMay : vector
%               Model parameter vector associated with the May fixing
%               component, passed to basketPricer.
%
%           rho : scalar
%               Correlation parameter between the two underlying
%               stochastic components.
%
%           thetaApr : vector
%               Remaining model inputs associated with the April
%               fixing component.
%
%           thetaMay : vector
%               Remaining model inputs associated with the May
%               fixing component.
%
%           M : integer
%               Number of Monte Carlo simulations used by basketPricer.
%               Must be even when antithetic variates are enabled.
%
%           D : positive scalar
%               Discount factor supplied to the basket pricing model.
%
%           seed : scalar
%               Random number generator seed used for reproducibility
%               of the Monte Carlo valuation.
%
%           useAntithetic : logical
%               Enables or disables antithetic variates in the
%               Monte Carlo simulation.
%
%   portfolioData : struct
%       Contains the portfolio configuration and current valuation state.
%
%       Required fields:
%           valuationDate : datetime
%               Current valuation date.
%
%           Kput : positive scalar
%               Strike of the long put component of the collar.
%
%           Kcall : positive scalar
%               Strike of the short call component of the collar.
%
%       Optional fields:
%           realizedApr : vector
%               Realized April fixing observations.
%
%           realizedMay : vector
%               Realized May fixing observations.
%
%           currentPositions : struct
%               Existing hedge positions carried into the current
%               valuation date:
%
%                   FutureApr
%                   FutureMay
%                   OptionApr
%                   OptionMay
%
%               OptionAprTicker and OptionMayTicker identify the
%               contracts associated with the existing option positions.
%
%           totalFixings : positive integer
%               Required for terminal valuation. Specifies the expected
%               total number of realized fixing observations.
%
%   parameters : struct, optional
%       Overrides the default strategy configuration.
%
%       Supported fields and default values:
%
%           notional                 = 1e6
%               Notional multiplier applied to the structure's Greek
%               exposures.
%
%           futureContractSize       = 1
%               Futures contract multiplier used in the hedge Greek
%               matrix and futures transaction-cost calculation.
%
%           optionContractSize       = 1
%               Option contract multiplier used in the hedge Greek
%               matrix and option transaction-cost calculation.
%
%           rebalanceFrequency       = 1
%               Rebalancing frequency recorded in the diagnostics.
%
%           deltaBump                = 0.01
%               Absolute futures-price perturbation used for central
%               finite-difference Delta estimation.
%
%           volBump                  = 0.001
%               Perturbation applied to the final element of the
%               corresponding pApr and pMay model parameter vectors
%               for central finite-difference Vega estimation.
%
%           includeTransactionCosts = true
%               Enables or disables bid-ask transaction-cost estimation.
%
%           maxRelativeSpread       = 0.20
%               Maximum admissible option relative bid-ask spread,
%               calculated as (Ask - Bid) / Mid.
%
%           minTimeValue            = 0.01
%               Minimum admissible option time value.
%
%           minHedgeIV              = 0.001
%               Minimum admissible implied volatility for hedge options.
%
%           hedgeVegaPersistence    = 0.70
%               Minimum ratio between the previous hedge option's Vega
%               and the highest available candidate Vega required to
%               retain the previous option contract.
%
%           aprOptionCloseDate      = datetime(2021,2,23)
%               Last permitted trading date for April hedge options.
%
%           aprContractCode         = "COJ21"
%               Futures contract identifier associated with April.
%
%           mayContractCode         = "COK21"
%               Futures contract identifier associated with May.
%
%   plotResults : logical, optional
%       Enables graphical representations of the hedging results.
%       Default: false.
%
% OUTPUTS:
%
%   hedgePositions : struct
%       Theoretical target hedge positions expressed in normalized
%       instrument quantities:
%
%           FutureApr
%           FutureMay
%           OptionApr
%           OptionMay
%           OptionAprTicker
%           OptionMayTicker
%
%       The target positions represent the quantities required to offset
%       the structure's estimated Delta and Vega exposures.
%
%       In terminal valuation, all target positions are set to zero.
%
%   hedgeOrders : struct
%       Executable hedge orders required to move from current positions
%       to target positions.
%
%       Main fields:
%           FutureApr, FutureMay
%               Incremental futures orders.
%
%           OptionApr, OptionMay
%               Incremental option orders associated with the selected
%               hedge contracts.
%
%           OptionAprTicker, OptionMayTicker
%               Identifiers of the selected hedge option contracts.
%
%           CloseOptionApr, OpenOptionApr
%           CloseOptionMay, OpenOptionMay
%               Explicit option closing and opening quantities.
%
%           CloseOptionAprTicker, CloseOptionMayTicker
%               Identifiers of existing option contracts to be closed.
%
%           CloseOptionAprExecutionPrice
%           OpenOptionAprExecutionPrice
%           CloseOptionMayExecutionPrice
%           OpenOptionMayExecutionPrice
%               Bid- or ask-side execution prices associated with
%               the corresponding option orders.
%
%       Positive quantities represent purchases and negative quantities
%       represent sales.
%
%   hedgeGreeks : table
%       Risk decomposition of the collar and its hedge.
%
%       Rows:
%           DeltaApr
%           DeltaMay
%           VegaApr
%           VegaMay
%
%       Columns:
%           StructureRisk
%               Notional-scaled Greek exposure of the unhedged collar.
%
%           HedgeRisk
%               Greek exposure generated by the theoretical hedge.
%
%           ResidualRisk
%               Combined structure and hedge exposure.
%
%   diagnostics : struct
%       Detailed information supporting the valuation, hedge construction,
%       execution and independent verification of the strategy.
%
%       Main fields:
%           structureValue
%               Net value of the collar, calculated as putPrice-callPrice.
%
%           putPrice, callPrice
%               Monte Carlo valuations of the respective basket options.
%
%           putSE, callSE
%               Standard errors returned by basketPricer.
%
%           structureGreeks
%               Notional-scaled Delta and Vega exposures.
%
%           hedgeMatrix
%               Instrument-to-Greek exposure matrix used to solve the
%               hedge system.
%
%           targetQuantities
%               Theoretical hedge quantities.
%
%           currentPositions
%               Existing hedge positions.
%
%           orderQuantities
%               Incremental hedge quantities.
%
%           transactionCosts
%               Transaction-cost decomposition across the four hedge
%               instruments.
%
%           totalTransactionCost
%               Aggregate estimated transaction costs.
%
%           optionOpenCosts, optionCloseCosts
%               Option opening and closing cost decomposition.
%
%           optionTickerChanged
%               Indicates whether the selected option contract differs
%               from the existing hedge contract.
%
%           optionCloseOrders, optionOpenOrders
%               Explicit option closing and opening quantities.
%
%           optionCloseTickers
%               Existing option contracts being liquidated.
%
%           optionCloseExecutionPrices
%           optionOpenExecutionPrices
%               Corresponding bid-ask execution prices.
%
%           bidPrices, askPrices, midPrices
%               Market quotes used for the hedge instruments.
%
%           optionIV, optionDelta, optionVega
%               Implied volatility and Greeks of the selected hedge
%               options.
%
%           hedgeOptionTickers
%               Selected hedge option identifiers.
%
%           optionSelectionApr, optionSelectionMay
%               Option-selection diagnostics for the two futures
%               maturities.
%
%           residualRisk
%               Residual Greek exposure after hedging.
%
%           conditionNumber
%               Condition number of the hedge Greek matrix.
%
%           rebalanceFrequency
%               Configured rebalancing frequency.
%
%           valuationDate
%               Current valuation date.
%
%           realizedApr, realizedMay
%               Realized fixing observations supplied to the pricing
%               model.
%
%           activeComponents
%               Indicates which fixing components remain active.
%
%           aprOptionTradingAllowed
%               Indicates whether April option trading is permitted.
%
%           aprOptionCloseOnly
%               Indicates whether the valuation date is the last
%               permitted April option trading date.
%
%           isTerminal
%               Identifies whether terminal valuation and liquidation
%               have been performed.
%
% METHODOLOGY:
%
%   1. INPUT VALIDATION AND PORTFOLIO STATE
%      Validates the market-data structure, model parameters, portfolio
%      configuration and existing hedge positions.
%      Determines which fixing components remain active and applies
%      the April option trading-date restriction.
%
%   2. HEDGE OPTION SELECTION
%      Evaluates candidate options separately for April and May futures.
%      Candidates must satisfy the relative bid-ask spread and time-value
%      filters and have a valid implied volatility and positive Vega.
%
%      The selected instrument is the candidate with the highest Vega,
%      subject to a persistence rule: the previously selected contract
%      is retained when its Vega is at least the specified fraction of
%      the highest available candidate Vega.
%
%   3. COLLAR VALUATION
%      Prices the long basket put and short basket call using basketPricer.
%      The net structure value is:
%
%          Structure Value = Put Price - Call Price
%
%      The same Monte Carlo configuration and random seed are used
%      across the valuation and finite-difference repricing calculations.
%
%   4. STRUCTURE GREEK ESTIMATION
%      Estimates April and May Delta using central finite differences:
%
%          Delta = [V(F + h) - V(F - h)] / (2h)
%
%      Estimates April and May Vega by perturbing the final element of
%      the corresponding model parameter vector:
%
%          Vega = [V(p + h) - V(p - h)] / (2h)
%
%      The sensitivities are calculated on the net collar value,
%      rather than on the individual option components.
%
%      The resulting exposures are multiplied by the portfolio notional.
%
%   5. HEDGE SYSTEM CONSTRUCTION
%      Builds a four-instrument, four-risk-factor exposure matrix.
%      Its rows correspond to April Delta, May Delta, April Vega and
%      May Vega; its columns correspond to April futures, May futures,
%      April options and May options.
%
%      The theoretical hedge is obtained by solving:
%
%          G * q = -StructureRisk
%
%      where G is the instrument Greek matrix and q is the vector
%      of hedge quantities.
%
%      Inactive instruments are excluded by setting their target
%      quantities to zero.
%
%   6. ORDER GENERATION
%      Computes the difference between target and existing futures
%      positions.
%
%      For options, distinguishes between opening, closing and
%      replacement orders. If the selected option ticker changes,
%      the existing contract is explicitly closed and the new contract
%      is opened.
%
%      Existing April option positions are liquidated on the last
%      permitted trading date. No April option trading is allowed
%      thereafter.
%
%   7. EXECUTION PRICES AND TRANSACTION COSTS
%      Uses the ask price for purchases and the bid price for sales.
%      Estimates transaction costs from half the quoted bid-ask spread
%      multiplied by the absolute order quantity and the relevant
%      contract multiplier.
%
%      Futures and options transaction costs are reported separately.
%      When transaction costs are disabled, all estimated costs are
%      set to zero.
%
%   8. TERMINAL VALUATION AND LIQUIDATION
%      When both fixing components are inactive, calls buildTerminalResult.
%      The terminal procedure validates the complete realized fixing
%      schedule and calculates the average realized fixing:
%
%          Average Fixing = Sum of Realized Fixings / Total Fixings
%
%      The terminal collar payoff is calculated directly:
%
%          Put Payoff  = max(Kput - Average Fixing, 0)
%
%          Call Payoff = max(Average Fixing - Kcall, 0)
%
%          Net Payoff  = Put Payoff - Call Payoff
%
%      All remaining futures and option positions are liquidated using
%      current-day market quotes. No new hedge positions are established.
%
% ASSUMPTIONS AND CONSTRAINTS:
%
%   - The April and May futures contracts are identified by their
%     respective contract codes.
%
%   - Market observations must be available for the valuation date
%     whenever non-terminal pricing is required.
%
%   - Active hedge instruments must have valid and executable
%     bid-ask quotes.
%
%   - The hedge Greek matrix must be sufficiently well-conditioned
%     to permit a stable numerical solution.
%
%   - The Monte Carlo simulation must be reproducible through the
%     supplied random seed.
%
%   - Antithetic variates require an even number of simulations.
%
%   - Previous option positions must be identified by their original
%     ticker and liquidated using current-day quotes.
%
%   - Stale option quotes are never used for position liquidation.
%
%   - Terminal valuation requires a complete and valid realized
%     fixing schedule.
%
%   - The rebalanceFrequency parameter is recorded in the diagnostics;
%     the actual scheduling of rebalancing is handled externally.
%
% DEPENDENCIES:
%
%   External functions:
%       basketPricer
%           Monte Carlo valuation of the basket put and call options.
%
%       impliedVol
%           Implied volatility inversion from option market prices.
%
%   Local functions:
%       buildTerminalResult
%           Terminal payoff valuation and final hedge liquidation.
%
%       getFuturePrice
%           Retrieves and validates futures settlement prices.
%
%       getFutureBidAsk
%           Retrieves and validates futures bid-ask quotes.
%
%       validateFutureQuote
%           Validates futures market quotes.
%
%       selectHedgeOption
%           Filters and ranks candidate hedge options.
%
%       findCurrentOptionQuote
%           Retrieves the current-day quote of an existing option.
%
%       validateOptionQuote
%           Validates option market quotes.
%
%       executionPrice
%           Determines the executable bid- or ask-side price.
%
%       transactionCostFromQuote
%           Calculates option bid-ask transaction costs.
%
%       calculateOptionGreeks
%           Computes hedge option implied volatility, Delta and Vega.
%
%   MATLAB functions/toolboxes:
%       datetime, table, normpdf, normcdf.
%
% NOTES:
%   - The hedge is constructed using a linear Delta-Vega risk-neutralization
%     system. It does not explicitly optimize transaction costs or impose
%     integer contract constraints.
%
%   - Theoretical target quantities and executable orders are distinct:
%     the former describe the desired hedge portfolio, whereas the latter
%     account for existing positions and contract replacement.
%
%   - structureValue and structureGreeks have different scaling
%     conventions: structureValue is the net model price, whereas
%     structureGreeks are multiplied by the configured notional.
%
%   - volBump is applied directly to the final component of pApr and pMay.
%     Its financial interpretation therefore depends on the parameter
%     convention implemented in basketPricer.
%
%   - The option-selection thresholds maxRelativeSpread, minTimeValue
%     and minHedgeIV are applied as instrument eligibility filters.
%
%   - Terminal payoff calculations use realized fixing observations
%     rather than Monte Carlo estimates.
%
% -------------------------------------------------------------------------


    if nargin < 5 || isempty(plotResults)
        plotResults = false;
    end

    if nargin < 4 || isempty(parameters)
        parameters = struct();
    end

    notional = 1e6;
    futureContractSize = 1;
    optionContractSize = 1;
    rebalanceFrequency = 1;
    deltaBump = 0.01;
    volBump = 0.001;
    includeTransactionCosts = true;
    maxRelativeSpread = 0.20;
    minTimeValue = 0.01;
    minHedgeIV = 0.001;
    hedgeVegaPersistence = 0.70;

    aprOptionCloseDate = datetime(2021,2,23);
    aprContractCode = "COJ21";
    mayContractCode = "COK21";

    if isfield(parameters,'notional')
        notional = parameters.notional;
    end

    if isfield(parameters,'futureContractSize')
        futureContractSize = parameters.futureContractSize;
    end

    if isfield(parameters,'optionContractSize')
        optionContractSize = parameters.optionContractSize;
    end

    if isfield(parameters,'rebalanceFrequency')
        rebalanceFrequency = parameters.rebalanceFrequency;
    end

    if isfield(parameters,'deltaBump')
        deltaBump = parameters.deltaBump;
    end

    if isfield(parameters,'volBump')
        volBump = parameters.volBump;
    end

    if isfield(parameters,'includeTransactionCosts')
        includeTransactionCosts = parameters.includeTransactionCosts;
    end

    if isfield(parameters,'maxRelativeSpread')
        maxRelativeSpread = parameters.maxRelativeSpread;
    end

    if isfield(parameters,'minTimeValue')
        minTimeValue = parameters.minTimeValue;
    end

    if isfield(parameters,'minHedgeIV')
        minHedgeIV = parameters.minHedgeIV;
    end

    if isfield(parameters,'hedgeVegaPersistence')
        hedgeVegaPersistence = parameters.hedgeVegaPersistence;
    end

    if isfield(parameters,'aprOptionCloseDate')
        aprOptionCloseDate = parameters.aprOptionCloseDate;
    end

    if isfield(parameters,'aprContractCode')
        aprContractCode = string(parameters.aprContractCode);
    end

    if isfield(parameters,'mayContractCode')
        mayContractCode = string(parameters.mayContractCode);
    end

    if ~isfield(marketData,'options') || ~istable(marketData.options)
        error('marketData.options must be a table.');
    end

    requiredModelFields = { ...
        'pApr','pMay','rho','thetaApr','thetaMay', ...
        'M','D','seed','useAntithetic'};

    for i = 1:numel(requiredModelFields)
        if ~isfield(modelData,requiredModelFields{i})
            error('Missing model parameter: %s', ...
                requiredModelFields{i});
        end
    end

    requiredPortfolioFields = { ...
        'valuationDate','Kput','Kcall'};

    for i = 1:numel(requiredPortfolioFields)
        if ~isfield(portfolioData,requiredPortfolioFields{i})
            error('Missing portfolio parameter: %s', ...
                requiredPortfolioFields{i});
        end
    end

    if notional <= 0 || futureContractSize <= 0 || ...
       optionContractSize <= 0 || rebalanceFrequency < 1
        error('Invalid strategy parameters.');
    end

    if deltaBump <= 0 || volBump <= 0 || ...
       maxRelativeSpread <= 0 || minTimeValue < 0 || ...
       minHedgeIV < 0 || hedgeVegaPersistence <= 0 || ...
       hedgeVegaPersistence > 1
        error('Invalid Greek, spread or option-selection parameters.');
    end

    M = modelData.M;
    D = modelData.D;
    seed = modelData.seed;
    useAntithetic = modelData.useAntithetic;

    rho = modelData.rho;
    pApr = modelData.pApr;
    pMay = modelData.pMay;

    thetaApr = modelData.thetaApr(:);
    thetaMay = modelData.thetaMay(:);

    Kput = portfolioData.Kput;
    Kcall = portfolioData.Kcall;
    valuationDate = portfolioData.valuationDate;

    if ~isscalar(rho) || ~isfinite(rho) || abs(rho) > 1
        error('Invalid correlation.');
    end

    if Kput <= 0 || Kcall <= 0
        error('Invalid collar strikes.');
    end

    if ~isscalar(M) || M <= 0 || M ~= floor(M)
        error('M must be a positive integer.');
    end

    if useAntithetic && mod(M,2) ~= 0
        error('M must be even when antithetic variates are used.');
    end

    if ~isscalar(D) || ~isfinite(D) || D <= 0
        error('Invalid discount factor.');
    end

    if isfield(portfolioData,'realizedApr')
        realizedApr = portfolioData.realizedApr(:);
    else
        realizedApr = [];
    end

    if isfield(portfolioData,'realizedMay')
        realizedMay = portfolioData.realizedMay(:);
    else
        realizedMay = [];
    end

    currentPositions = struct( ...
        'FutureApr',0, ...
        'FutureMay',0, ...
        'OptionApr',0, ...
        'OptionMay',0, ...
        'OptionAprTicker',"", ...
        'OptionMayTicker',"");

    if isfield(portfolioData,'currentPositions')

        suppliedPositions = portfolioData.currentPositions;

        numericFields = { ...
            'FutureApr','FutureMay','OptionApr','OptionMay'};

        for i = 1:numel(numericFields)

            field = numericFields{i};

            if isfield(suppliedPositions,field)
                currentPositions.(field) = suppliedPositions.(field);
            end

        end

        if isfield(suppliedPositions,'OptionAprTicker')
            currentPositions.OptionAprTicker = ...
                string(suppliedPositions.OptionAprTicker);
        end

        if isfield(suppliedPositions,'OptionMayTicker')
            currentPositions.OptionMayTicker = ...
                string(suppliedPositions.OptionMayTicker);
        end

    end

    aprActive = ~isempty(thetaApr);
    mayActive = ~isempty(thetaMay);

    aprOptionCloseOnly = valuationDate == aprOptionCloseDate;

    aprOptionTradingAllowed = ...
        aprActive && valuationDate < aprOptionCloseDate;

    if valuationDate > aprOptionCloseDate && ...
       currentPositions.OptionApr ~= 0

        error(['Apr option position must have been liquidated ', ...
            'on its last permitted trading date.']);

    end

    if ~aprActive && ~mayActive

        [hedgePositions,hedgeOrders,hedgeGreeks,diagnostics] = ...
            buildTerminalResult( ...
                marketData,portfolioData,currentPositions, ...
                realizedApr,realizedMay,Kput,Kcall, ...
                notional,futureContractSize,optionContractSize, ...
                includeTransactionCosts,valuationDate, ...
                aprOptionCloseDate,aprContractCode,mayContractCode, ...
                rebalanceFrequency,plotResults);

        return;

    end

    optionsToday = marketData.options( ...
        marketData.options.date == valuationDate,:);

    if isempty(optionsToday)
        error('No market observations available for valuation date.');
    end

    aprRows = optionsToday( ...
        string(optionsToday.future_contract_code) == aprContractCode,:);

    mayRows = optionsToday( ...
        string(optionsToday.future_contract_code) == mayContractCode,:);

    FApr = getFuturePrice(marketData,aprRows,'futureApr');
    FMay = getFuturePrice(marketData,mayRows,'futureMay');

    if ~isfinite(FApr) || ~isfinite(FMay) || ...
       FApr <= 0 || FMay <= 0
        error('Invalid underlying futures prices.');
    end

    aprFutureBid = NaN;
    aprFutureAsk = NaN;
    mayFutureBid = NaN;
    mayFutureAsk = NaN;

    if aprActive || currentPositions.FutureApr ~= 0
        [aprFutureBid,aprFutureAsk] = ...
            getFutureBidAsk(marketData,aprRows,'futureApr');
    end

    if mayActive || currentPositions.FutureMay ~= 0
        [mayFutureBid,mayFutureAsk] = ...
            getFutureBidAsk(marketData,mayRows,'futureMay');
    end

    if aprOptionTradingAllowed

        [aprOption,aprSelection] = selectHedgeOption( ...
            aprRows,FApr,valuationDate, ...
            maxRelativeSpread,minTimeValue,minHedgeIV, ...
            hedgeVegaPersistence,currentPositions.OptionAprTicker);

    else

        aprOption = table();
        aprSelection = struct();

    end

    if mayActive

        [mayOption,maySelection] = selectHedgeOption( ...
            mayRows,FMay,valuationDate, ...
            maxRelativeSpread,minTimeValue,minHedgeIV, ...
            hedgeVegaPersistence,currentPositions.OptionMayTicker);

    else

        mayOption = table();
        maySelection = struct();

    end

    [putPrice,putSE] = basketPricer( ...
        FApr,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic, ...
        realizedApr,realizedMay);

    [callPrice,callSE] = basketPricer( ...
        FApr,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic, ...
        realizedApr,realizedMay);

    structureValue = putPrice-callPrice;

    [putAprUp,~] = basketPricer( ...
        FApr+deltaBump,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [putAprDown,~] = basketPricer( ...
        FApr-deltaBump,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callAprUp,~] = basketPricer( ...
        FApr+deltaBump,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callAprDown,~] = basketPricer( ...
        FApr-deltaBump,FMay,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    deltaApr = ((putAprUp-callAprUp) - ...
                (putAprDown-callAprDown))/(2*deltaBump);

    [putMayUp,~] = basketPricer( ...
        FApr,FMay+deltaBump,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [putMayDown,~] = basketPricer( ...
        FApr,FMay-deltaBump,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callMayUp,~] = basketPricer( ...
        FApr,FMay+deltaBump,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callMayDown,~] = basketPricer( ...
        FApr,FMay-deltaBump,pApr,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    deltaMay = ((putMayUp-callMayUp) - ...
                (putMayDown-callMayDown))/(2*deltaBump);

    pAprUp = pApr;
    pAprDown = pApr;

    pAprUp(end) = pAprUp(end)+volBump;
    pAprDown(end) = pAprDown(end)-volBump;

    [putAprVolUp,~] = basketPricer( ...
        FApr,FMay,pAprUp,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [putAprVolDown,~] = basketPricer( ...
        FApr,FMay,pAprDown,pMay,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callAprVolUp,~] = basketPricer( ...
        FApr,FMay,pAprUp,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callAprVolDown,~] = basketPricer( ...
        FApr,FMay,pAprDown,pMay,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    vegaApr = ((putAprVolUp-callAprVolUp) - ...
               (putAprVolDown-callAprVolDown))/(2*volBump);

    pMayUp = pMay;
    pMayDown = pMay;

    pMayUp(end) = pMayUp(end)+volBump;
    pMayDown(end) = pMayDown(end)-volBump;

    [putMayVolUp,~] = basketPricer( ...
        FApr,FMay,pApr,pMayUp,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [putMayVolDown,~] = basketPricer( ...
        FApr,FMay,pApr,pMayDown,rho, ...
        thetaApr,thetaMay,Kput,'Put', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callMayVolUp,~] = basketPricer( ...
        FApr,FMay,pApr,pMayUp,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    [callMayVolDown,~] = basketPricer( ...
        FApr,FMay,pApr,pMayDown,rho, ...
        thetaApr,thetaMay,Kcall,'Call', ...
        M,D,seed,useAntithetic,realizedApr,realizedMay);

    vegaMay = ((putMayVolUp-callMayVolUp) - ...
               (putMayVolDown-callMayVolDown))/(2*volBump);

    if ~aprActive
        deltaApr = 0;
        vegaApr = 0;
    end

    if ~mayActive
        deltaMay = 0;
        vegaMay = 0;
    end

    structureRisk = notional * ...
        [deltaApr;deltaMay;vegaApr;vegaMay];

    hedgeOptionTickers = strings(2,1);

    optionDelta = zeros(2,1);
    optionVega = zeros(2,1);
    optionIV = NaN(2,1);

    if aprOptionTradingAllowed

        hedgeOptionTickers(1) = string(aprOption.option_ticker);

        [optionDelta(1),optionVega(1),optionIV(1)] = ...
            calculateOptionGreeks(aprOption,FApr);

    end

    if mayActive

        hedgeOptionTickers(2) = string(mayOption.option_ticker);

        [optionDelta(2),optionVega(2),optionIV(2)] = ...
            calculateOptionGreeks(mayOption,FMay);

    end

    bidPrices = NaN(4,1);
    askPrices = NaN(4,1);

    if aprActive || currentPositions.FutureApr ~= 0
        bidPrices(1) = aprFutureBid;
        askPrices(1) = aprFutureAsk;
    end

    if mayActive || currentPositions.FutureMay ~= 0
        bidPrices(2) = mayFutureBid;
        askPrices(2) = mayFutureAsk;
    end

    if aprOptionTradingAllowed
        bidPrices(3) = double(aprOption.option_bid);
        askPrices(3) = double(aprOption.option_ask);
    end

    if mayActive
        bidPrices(4) = double(mayOption.option_bid);
        askPrices(4) = double(mayOption.option_ask);
    end

    active = [ ...
        aprActive;
        mayActive;
        aprOptionTradingAllowed;
        mayActive];

    G = eye(4);

    if aprActive
        G(1,1) = futureContractSize;
    end

    if aprOptionTradingAllowed
        G(1,3) = optionContractSize*optionDelta(1);
        G(3,3) = optionContractSize*optionVega(1);
    end

    if mayActive
        G(2,2) = futureContractSize;
        G(2,4) = optionContractSize*optionDelta(2);
        G(4,4) = optionContractSize*optionVega(2);
    end

    if rcond(G) < 1e-10
        error('Hedge Greek matrix is singular or ill-conditioned.');
    end

    targetQuantities = G \ (-structureRisk);

    targetQuantities(~active) = 0;

    if any(~isfinite(targetQuantities))
        error('Invalid hedge quantities.');
    end

    hedgePositions = struct( ...
        'FutureApr',targetQuantities(1), ...
        'FutureMay',targetQuantities(2), ...
        'OptionApr',targetQuantities(3), ...
        'OptionMay',targetQuantities(4), ...
        'OptionAprTicker',hedgeOptionTickers(1), ...
        'OptionMayTicker',hedgeOptionTickers(2));

    currentVector = [ ...
        currentPositions.FutureApr;
        currentPositions.FutureMay;
        currentPositions.OptionApr;
        currentPositions.OptionMay];

    futureOrderApr = ...
        targetQuantities(1)-currentPositions.FutureApr;

    futureOrderMay = ...
        targetQuantities(2)-currentPositions.FutureMay;

    aprTickerChanged = aprOptionTradingAllowed && ...
        currentPositions.OptionApr ~= 0 && ...
        currentPositions.OptionAprTicker ~= hedgeOptionTickers(1);

    mayTickerChanged = mayActive && ...
        currentPositions.OptionMay ~= 0 && ...
        currentPositions.OptionMayTicker ~= hedgeOptionTickers(2);

    closeOptionApr = 0;
    openOptionApr = 0;

    closeOptionMay = 0;
    openOptionMay = 0;

    closeOptionAprTicker = "";
    closeOptionMayTicker = "";

    closeOptionAprBid = NaN;
    closeOptionAprAsk = NaN;
    closeOptionMayBid = NaN;
    closeOptionMayAsk = NaN;

    closeOptionAprExecutionPrice = NaN;
    closeOptionMayExecutionPrice = NaN;

    openOptionAprExecutionPrice = NaN;
    openOptionMayExecutionPrice = NaN;

    aprCloseCost = 0;
    aprOpenCost = 0;
    mayCloseCost = 0;
    mayOpenCost = 0;

    if aprOptionCloseOnly

        if currentPositions.OptionApr ~= 0

            closeOptionApr = -currentPositions.OptionApr;
            closeOptionAprTicker = currentPositions.OptionAprTicker;

            if strlength(closeOptionAprTicker) == 0
                error('Apr option ticker is missing for liquidation.');
            end

            oldAprOption = findCurrentOptionQuote( ...
                optionsToday,aprContractCode,closeOptionAprTicker);

            closeOptionAprBid = double(oldAprOption.option_bid);
            closeOptionAprAsk = double(oldAprOption.option_ask);

            validateOptionQuote( ...
                closeOptionAprBid,closeOptionAprAsk, ...
                closeOptionAprTicker);

            closeOptionAprExecutionPrice = ...
                executionPrice(closeOptionApr, ...
                closeOptionAprBid,closeOptionAprAsk);

            if includeTransactionCosts
                aprCloseCost = transactionCostFromQuote( ...
                    closeOptionApr,closeOptionAprBid, ...
                    closeOptionAprAsk,optionContractSize);
            end

        end

    elseif aprOptionTradingAllowed

        if aprTickerChanged

            closeOptionApr = -currentPositions.OptionApr;
            closeOptionAprTicker = currentPositions.OptionAprTicker;

            oldAprOption = findCurrentOptionQuote( ...
                optionsToday,aprContractCode,closeOptionAprTicker);

            closeOptionAprBid = double(oldAprOption.option_bid);
            closeOptionAprAsk = double(oldAprOption.option_ask);

            validateOptionQuote( ...
                closeOptionAprBid,closeOptionAprAsk, ...
                closeOptionAprTicker);

            closeOptionAprExecutionPrice = ...
                executionPrice(closeOptionApr, ...
                closeOptionAprBid,closeOptionAprAsk);

            openOptionApr = targetQuantities(3);

        else

            openOptionApr = ...
                targetQuantities(3)-currentPositions.OptionApr;

        end

        openOptionAprExecutionPrice = ...
            executionPrice(openOptionApr, ...
            double(aprOption.option_bid), ...
            double(aprOption.option_ask));

        if includeTransactionCosts

            aprOpenCost = transactionCostFromQuote( ...
                openOptionApr, ...
                double(aprOption.option_bid), ...
                double(aprOption.option_ask), ...
                optionContractSize);

            if aprTickerChanged

                aprCloseCost = transactionCostFromQuote( ...
                    closeOptionApr,closeOptionAprBid, ...
                    closeOptionAprAsk,optionContractSize);

            end

        end

    end

    if mayActive

        if mayTickerChanged

            closeOptionMay = -currentPositions.OptionMay;
            closeOptionMayTicker = currentPositions.OptionMayTicker;

            oldMayOption = findCurrentOptionQuote( ...
                optionsToday,mayContractCode,closeOptionMayTicker);

            closeOptionMayBid = double(oldMayOption.option_bid);
            closeOptionMayAsk = double(oldMayOption.option_ask);

            validateOptionQuote( ...
                closeOptionMayBid,closeOptionMayAsk, ...
                closeOptionMayTicker);

            closeOptionMayExecutionPrice = ...
                executionPrice(closeOptionMay, ...
                closeOptionMayBid,closeOptionMayAsk);

            openOptionMay = targetQuantities(4);

        else

            openOptionMay = ...
                targetQuantities(4)-currentPositions.OptionMay;

        end

        openOptionMayExecutionPrice = ...
            executionPrice(openOptionMay, ...
            double(mayOption.option_bid), ...
            double(mayOption.option_ask));

        if includeTransactionCosts

            mayOpenCost = transactionCostFromQuote( ...
                openOptionMay, ...
                double(mayOption.option_bid), ...
                double(mayOption.option_ask), ...
                optionContractSize);

            if mayTickerChanged

                mayCloseCost = transactionCostFromQuote( ...
                    closeOptionMay,closeOptionMayBid, ...
                    closeOptionMayAsk,optionContractSize);

            end

        end

    end

    optionOrderApr = openOptionApr;
    optionOrderMay = openOptionMay;

    orderQuantities = [ ...
        futureOrderApr;
        futureOrderMay;
        optionOrderApr;
        optionOrderMay];

    hedgeOrders = struct( ...
        'FutureApr',futureOrderApr, ...
        'FutureMay',futureOrderMay, ...
        'OptionApr',optionOrderApr, ...
        'OptionMay',optionOrderMay, ...
        'OptionAprTicker',hedgeOptionTickers(1), ...
        'OptionMayTicker',hedgeOptionTickers(2), ...
        'CloseOptionApr',closeOptionApr, ...
        'OpenOptionApr',openOptionApr, ...
        'CloseOptionMay',closeOptionMay, ...
        'OpenOptionMay',openOptionMay, ...
        'CloseOptionAprTicker',closeOptionAprTicker, ...
        'CloseOptionMayTicker',closeOptionMayTicker, ...
        'CloseOptionAprExecutionPrice',closeOptionAprExecutionPrice, ...
        'OpenOptionAprExecutionPrice',openOptionAprExecutionPrice, ...
        'CloseOptionMayExecutionPrice',closeOptionMayExecutionPrice, ...
        'OpenOptionMayExecutionPrice',openOptionMayExecutionPrice);

    midPrices = (bidPrices+askPrices)/2;

    if any(~isfinite(bidPrices(active))) || ...
       any(~isfinite(askPrices(active))) || ...
       any(bidPrices(active) <= 0) || ...
       any(askPrices(active) < bidPrices(active))

        error('Invalid bid-ask quotes for active hedge instruments.');
    end

    if includeTransactionCosts

        futureCosts = 0;
        futureCostsMay = 0;

        if futureOrderApr ~= 0

            validateFutureQuote(aprFutureBid,aprFutureAsk);

            futureCosts = ...
                abs(futureOrderApr)*(aprFutureAsk-aprFutureBid)/2 * ...
                futureContractSize;

        end

        if futureOrderMay ~= 0

            validateFutureQuote(mayFutureBid,mayFutureAsk);

            futureCostsMay = ...
                abs(futureOrderMay)*(mayFutureAsk-mayFutureBid)/2 * ...
                futureContractSize;

        end

        transactionCosts = [ ...
            futureCosts;
            futureCostsMay;
            aprOpenCost+aprCloseCost;
            mayOpenCost+mayCloseCost];

    else

        transactionCosts = zeros(4,1);

        aprOpenCost = 0;
        aprCloseCost = 0;
        mayOpenCost = 0;
        mayCloseCost = 0;

    end

    totalTransactionCost = sum(transactionCosts);

    hedgeRisk = G*targetQuantities;

    residualRisk = structureRisk+hedgeRisk;

    hedgeGreeks = table( ...
        structureRisk,hedgeRisk,residualRisk, ...
        'VariableNames', ...
        {'StructureRisk','HedgeRisk','ResidualRisk'}, ...
        'RowNames', ...
        {'DeltaApr','DeltaMay','VegaApr','VegaMay'});

    diagnostics = struct();

    diagnostics.structureValue = structureValue;
    diagnostics.putPrice = putPrice;
    diagnostics.callPrice = callPrice;
    diagnostics.putSE = putSE;
    diagnostics.callSE = callSE;

    diagnostics.structureGreeks = ...
        [deltaApr;deltaMay;vegaApr;vegaMay];

    diagnostics.hedgeMatrix = G;
    diagnostics.targetQuantities = targetQuantities;
    diagnostics.currentPositions = currentVector;
    diagnostics.orderQuantities = orderQuantities;

    diagnostics.transactionCosts = transactionCosts;
    diagnostics.totalTransactionCost = totalTransactionCost;

    diagnostics.futureTransactionCosts = ...
        [transactionCosts(1);transactionCosts(2)];

    diagnostics.optionOpenCosts = ...
        [aprOpenCost;mayOpenCost];

    diagnostics.optionCloseCosts = ...
        [aprCloseCost;mayCloseCost];

    diagnostics.optionTickerChanged = ...
        [aprTickerChanged;mayTickerChanged];

    diagnostics.optionCloseOrders = ...
        [closeOptionApr;closeOptionMay];

    diagnostics.optionOpenOrders = ...
        [openOptionApr;openOptionMay];

    diagnostics.optionCloseTickers = ...
        [closeOptionAprTicker;closeOptionMayTicker];

    diagnostics.optionCloseExecutionPrices = ...
        [closeOptionAprExecutionPrice;closeOptionMayExecutionPrice];

    diagnostics.optionOpenExecutionPrices = ...
        [openOptionAprExecutionPrice;openOptionMayExecutionPrice];

    diagnostics.bidPrices = bidPrices;
    diagnostics.askPrices = askPrices;
    diagnostics.midPrices = midPrices;

    diagnostics.optionIV = optionIV;
    diagnostics.optionDelta = optionDelta;
    diagnostics.optionVega = optionVega;

    diagnostics.hedgeOptionTickers = hedgeOptionTickers;

    diagnostics.optionSelectionApr = aprSelection;
    diagnostics.optionSelectionMay = maySelection;

    diagnostics.residualRisk = residualRisk;
    diagnostics.conditionNumber = cond(G);
    diagnostics.rebalanceFrequency = rebalanceFrequency;
    diagnostics.valuationDate = valuationDate;

    diagnostics.realizedApr = realizedApr;
    diagnostics.realizedMay = realizedMay;
    diagnostics.activeComponents = [aprActive;mayActive];

    diagnostics.aprOptionTradingAllowed = aprOptionTradingAllowed;
    diagnostics.aprOptionCloseOnly = aprOptionCloseOnly;
    diagnostics.isTerminal = false;

    if plotResults

        riskNames = { ...
            'Delta Apr','Delta May','Vega Apr','Vega May'};

        figure('Name','Hedge Strategy - Risk Exposure');

        bar([structureRisk,hedgeRisk,residualRisk]);

        set(gca,'XTickLabel',riskNames);
        ylabel('Risk Exposure');
        title('Risk Before and After Hedging');
        legend('Structure','Hedge','Residual','Location','best');
        grid on;

        instrumentNames = { ...
            'Future Apr','Future May','Option Apr','Option May'};

        figure('Name','Hedge Strategy - Positions');

        bar([currentVector,targetQuantities,orderQuantities]);

        set(gca,'XTickLabel',instrumentNames);
        ylabel('Normalized Units');
        title('Hedge Positions and Orders');
        legend('Current Positions','Target Positions', ...
            'Orders','Location','best');
        grid on;

        figure('Name','Hedge Strategy - Transaction Costs');

        bar(transactionCosts);

        set(gca,'XTickLabel',instrumentNames);
        ylabel('Transaction Cost');
        title('Bid-Ask Transaction Costs');
        grid on;

    end

end


function [hedgePositions,hedgeOrders,hedgeGreeks,diagnostics] = ...
    buildTerminalResult( ...
        marketData,portfolioData,currentPositions, ...
        realizedApr,realizedMay,Kput,Kcall, ...
        notional,futureContractSize,optionContractSize, ...
        includeTransactionCosts,valuationDate, ...
        aprOptionCloseDate,aprContractCode,mayContractCode, ...
        rebalanceFrequency,plotResults)

    if ~isfield(portfolioData,'totalFixings')
        error(['Terminal valuation requires portfolioData.totalFixings ', ...
            'to validate the completed fixing schedule.']);
    end

    totalFixings = portfolioData.totalFixings;

    if ~isscalar(totalFixings) || ~isfinite(totalFixings) || ...
       totalFixings <= 0 || totalFixings ~= floor(totalFixings)
        error('portfolioData.totalFixings must be a positive integer.');
    end

    if numel(realizedApr)+numel(realizedMay) ~= totalFixings
        error(['Incomplete or inconsistent realized fixing set: ', ...
            'expected %d observations, found %d.'], ...
            totalFixings,numel(realizedApr)+numel(realizedMay));
    end

    allFixings = [realizedApr;realizedMay];

    if any(~isfinite(allFixings)) || any(allFixings <= 0)
        error('Realized fixing prices must be finite and positive.');
    end

    if valuationDate > aprOptionCloseDate && ...
       currentPositions.OptionApr ~= 0
        error(['Apr option position remains open after its last ', ...
            'permitted trading date. No stale quote will be used.']);
    end

    averageFixing = sum(allFixings)/totalFixings;

    putPrice = max(Kput-averageFixing,0);
    callPrice = max(averageFixing-Kcall,0);

    structureValue = putPrice-callPrice;

    structureRisk = zeros(4,1);
    hedgeRisk = zeros(4,1);
    residualRisk = zeros(4,1);

    targetQuantities = zeros(4,1);

    currentVector = [ ...
        currentPositions.FutureApr;
        currentPositions.FutureMay;
        currentPositions.OptionApr;
        currentPositions.OptionMay];

    futureOrderApr = -currentPositions.FutureApr;
    futureOrderMay = -currentPositions.FutureMay;

    closeOptionApr = 0;
    closeOptionMay = 0;

    closeOptionAprTicker = "";
    closeOptionMayTicker = "";

    closeOptionAprExecutionPrice = NaN;
    closeOptionMayExecutionPrice = NaN;

    closeOptionAprBid = NaN;
    closeOptionAprAsk = NaN;
    closeOptionMayBid = NaN;
    closeOptionMayAsk = NaN;

    aprCloseCost = 0;
    mayCloseCost = 0;

    aprFutureBid = NaN;
    aprFutureAsk = NaN;
    mayFutureBid = NaN;
    mayFutureAsk = NaN;

    if futureOrderApr ~= 0

        [aprFutureBid,aprFutureAsk] = ...
            getFutureBidAsk(marketData,table(),'futureApr');

        validateFutureQuote(aprFutureBid,aprFutureAsk);

    end

    if futureOrderMay ~= 0

        [mayFutureBid,mayFutureAsk] = ...
            getFutureBidAsk(marketData,table(),'futureMay');

        validateFutureQuote(mayFutureBid,mayFutureAsk);

    end

    optionsToday = marketData.options( ...
        marketData.options.date == valuationDate,:);

    if currentPositions.OptionMay ~= 0

        if isempty(optionsToday)
            error('No current-day option quotes available for May liquidation.');
        end

        if strlength(currentPositions.OptionMayTicker) == 0
            error('May option ticker is missing for terminal liquidation.');
        end

        closeOptionMay = -currentPositions.OptionMay;
        closeOptionMayTicker = currentPositions.OptionMayTicker;

        oldMayOption = findCurrentOptionQuote( ...
            optionsToday,mayContractCode,closeOptionMayTicker);

        closeOptionMayBid = double(oldMayOption.option_bid);
        closeOptionMayAsk = double(oldMayOption.option_ask);

        validateOptionQuote( ...
            closeOptionMayBid,closeOptionMayAsk,closeOptionMayTicker);

        closeOptionMayExecutionPrice = ...
            executionPrice(closeOptionMay, ...
            closeOptionMayBid,closeOptionMayAsk);

        if includeTransactionCosts
            mayCloseCost = transactionCostFromQuote( ...
                closeOptionMay,closeOptionMayBid, ...
                closeOptionMayAsk,optionContractSize);
        end

    end

    if currentPositions.OptionApr ~= 0

        if isempty(optionsToday)
            error('No current-day option quotes available for Apr liquidation.');
        end

        if strlength(currentPositions.OptionAprTicker) == 0
            error('Apr option ticker is missing for terminal liquidation.');
        end

        closeOptionApr = -currentPositions.OptionApr;
        closeOptionAprTicker = currentPositions.OptionAprTicker;

        oldAprOption = findCurrentOptionQuote( ...
            optionsToday,aprContractCode,closeOptionAprTicker);

        closeOptionAprBid = double(oldAprOption.option_bid);
        closeOptionAprAsk = double(oldAprOption.option_ask);

        validateOptionQuote( ...
            closeOptionAprBid,closeOptionAprAsk,closeOptionAprTicker);

        closeOptionAprExecutionPrice = ...
            executionPrice(closeOptionApr, ...
            closeOptionAprBid,closeOptionAprAsk);

        if includeTransactionCosts
            aprCloseCost = transactionCostFromQuote( ...
                closeOptionApr,closeOptionAprBid, ...
                closeOptionAprAsk,optionContractSize);
        end

    end

    futureCostApr = 0;
    futureCostMay = 0;

    if includeTransactionCosts

        if futureOrderApr ~= 0
            futureCostApr = ...
                abs(futureOrderApr)*(aprFutureAsk-aprFutureBid)/2 * ...
                futureContractSize;
        end

        if futureOrderMay ~= 0
            futureCostMay = ...
                abs(futureOrderMay)*(mayFutureAsk-mayFutureBid)/2 * ...
                futureContractSize;
        end

    else

        aprCloseCost = 0;
        mayCloseCost = 0;

    end

    transactionCosts = [ ...
        futureCostApr;
        futureCostMay;
        aprCloseCost;
        mayCloseCost];

    totalTransactionCost = sum(transactionCosts);

    hedgePositions = struct( ...
        'FutureApr',0, ...
        'FutureMay',0, ...
        'OptionApr',0, ...
        'OptionMay',0, ...
        'OptionAprTicker',"", ...
        'OptionMayTicker',"");

    hedgeOrders = struct( ...
        'FutureApr',futureOrderApr, ...
        'FutureMay',futureOrderMay, ...
        'OptionApr',0, ...
        'OptionMay',0, ...
        'OptionAprTicker',"", ...
        'OptionMayTicker',"", ...
        'CloseOptionApr',closeOptionApr, ...
        'OpenOptionApr',0, ...
        'CloseOptionMay',closeOptionMay, ...
        'OpenOptionMay',0, ...
        'CloseOptionAprTicker',closeOptionAprTicker, ...
        'CloseOptionMayTicker',closeOptionMayTicker, ...
        'CloseOptionAprExecutionPrice',closeOptionAprExecutionPrice, ...
        'OpenOptionAprExecutionPrice',NaN, ...
        'CloseOptionMayExecutionPrice',closeOptionMayExecutionPrice, ...
        'OpenOptionMayExecutionPrice',NaN);

    orderQuantities = [ ...
        futureOrderApr;
        futureOrderMay;
        0;
        0];

    bidPrices = NaN(4,1);
    askPrices = NaN(4,1);

    if futureOrderApr ~= 0
        bidPrices(1) = aprFutureBid;
        askPrices(1) = aprFutureAsk;
    end

    if futureOrderMay ~= 0
        bidPrices(2) = mayFutureBid;
        askPrices(2) = mayFutureAsk;
    end

    if currentPositions.OptionApr ~= 0
        bidPrices(3) = closeOptionAprBid;
        askPrices(3) = closeOptionAprAsk;
    end

    if currentPositions.OptionMay ~= 0
        bidPrices(4) = closeOptionMayBid;
        askPrices(4) = closeOptionMayAsk;
    end

    midPrices = (bidPrices+askPrices)/2;

    hedgeGreeks = table( ...
        structureRisk,hedgeRisk,residualRisk, ...
        'VariableNames', ...
        {'StructureRisk','HedgeRisk','ResidualRisk'}, ...
        'RowNames', ...
        {'DeltaApr','DeltaMay','VegaApr','VegaMay'});

    diagnostics = struct();

    diagnostics.structureValue = structureValue;
    diagnostics.putPrice = putPrice;
    diagnostics.callPrice = callPrice;
    diagnostics.putSE = 0;
    diagnostics.callSE = 0;

    diagnostics.averageFixing = averageFixing;
    diagnostics.totalFixings = totalFixings;

    diagnostics.structureGreeks = zeros(4,1);
    diagnostics.hedgeMatrix = eye(4);
    diagnostics.targetQuantities = targetQuantities;
    diagnostics.currentPositions = currentVector;
    diagnostics.orderQuantities = orderQuantities;

    diagnostics.transactionCosts = transactionCosts;
    diagnostics.totalTransactionCost = totalTransactionCost;

    diagnostics.futureTransactionCosts = ...
        [futureCostApr;futureCostMay];

    diagnostics.optionOpenCosts = zeros(2,1);
    diagnostics.optionCloseCosts = [aprCloseCost;mayCloseCost];

    diagnostics.optionTickerChanged = false(2,1);

    diagnostics.optionCloseOrders = ...
        [closeOptionApr;closeOptionMay];

    diagnostics.optionOpenOrders = zeros(2,1);

    diagnostics.optionCloseTickers = ...
        [closeOptionAprTicker;closeOptionMayTicker];

    diagnostics.optionCloseExecutionPrices = ...
        [closeOptionAprExecutionPrice;closeOptionMayExecutionPrice];

    diagnostics.optionOpenExecutionPrices = [NaN;NaN];

    diagnostics.bidPrices = bidPrices;
    diagnostics.askPrices = askPrices;
    diagnostics.midPrices = midPrices;

    diagnostics.optionIV = NaN(2,1);
    diagnostics.optionDelta = zeros(2,1);
    diagnostics.optionVega = zeros(2,1);

    diagnostics.hedgeOptionTickers = strings(2,1);

    diagnostics.optionSelectionApr = struct();
    diagnostics.optionSelectionMay = struct();

    diagnostics.residualRisk = residualRisk;
    diagnostics.conditionNumber = 1;
    diagnostics.rebalanceFrequency = rebalanceFrequency;
    diagnostics.valuationDate = valuationDate;

    diagnostics.realizedApr = realizedApr;
    diagnostics.realizedMay = realizedMay;
    diagnostics.activeComponents = [false;false];

    diagnostics.aprOptionTradingAllowed = false;
    diagnostics.aprOptionCloseOnly = false;
    diagnostics.isTerminal = true;

    if plotResults

        figure('Name','Hedge Strategy - Terminal Payoff');

        bar([putPrice,-callPrice,structureValue]);

        set(gca,'XTickLabel',{'Long Put','Short Call','Net Collar'});
        ylabel('Value');
        title('Realized Terminal Collar Payoff');
        grid on;

        figure('Name','Hedge Strategy - Terminal Liquidation');

        bar([currentVector,targetQuantities,orderQuantities]);

        set(gca,'XTickLabel', ...
            {'Future Apr','Future May','Option Apr','Option May'});

        ylabel('Normalized Units');
        title('Terminal Hedge Liquidation');
        legend('Current Positions','Target Positions', ...
            'Orders','Location','best');
        grid on;

        figure('Name','Hedge Strategy - Terminal Transaction Costs');

        bar(transactionCosts);

        set(gca,'XTickLabel', ...
            {'Future Apr','Future May','Option Apr','Option May'});

        ylabel('Transaction Cost');
        title('Terminal Bid-Ask Transaction Costs');
        grid on;

    end

end


function F = getFuturePrice(marketData,contractRows,fieldName)

    if isfield(marketData,fieldName)

        F = double(marketData.(fieldName));

    else

        if isempty(contractRows)
            error(['Cannot obtain futures price: missing contract data ', ...
                'and marketData.%s.'],fieldName);
        end

        prices = unique(double(contractRows.underlying_settlement));

        prices = prices(isfinite(prices));

        if numel(prices) ~= 1
            error('Expected one unique futures settlement price.');
        end

        F = prices(1);

    end

    if ~isscalar(F) || ~isfinite(F) || F <= 0
        error('Invalid futures settlement price.');
    end

end


function [bid,ask] = getFutureBidAsk(marketData,contractRows,fieldName)

    bidField = [fieldName,'Bid'];
    askField = [fieldName,'Ask'];

    if isfield(marketData,bidField) && isfield(marketData,askField)

        bid = double(marketData.(bidField));
        ask = double(marketData.(askField));

    else

        if isempty(contractRows)
            error(['Missing futures bid-ask quotes. Supply ', ...
                'marketData.%s and marketData.%s.'], ...
                bidField,askField);
        end

        bids = unique(double(contractRows.underlying_bid));
        asks = unique(double(contractRows.underlying_ask));

        bids = bids(isfinite(bids));
        asks = asks(isfinite(asks));

        if numel(bids) ~= 1 || numel(asks) ~= 1
            error('Expected one unique futures bid and ask quote.');
        end

        bid = bids(1);
        ask = asks(1);

    end

    validateFutureQuote(bid,ask);

end


function validateFutureQuote(bid,ask)

    if ~isscalar(bid) || ~isscalar(ask) || ...
       ~isfinite(bid) || ~isfinite(ask) || ...
       bid <= 0 || ask < bid

        error('Invalid futures bid-ask quote.');

    end

end


function [selectedOption,selectionInfo] = selectHedgeOption( ...
    contractRows,F,valuationDate,maxRelativeSpread, ...
    minTimeValue,minHedgeIV,vegaPersistence,previousTicker)

    if isempty(contractRows)
        error('No options available for the requested futures contract.');
    end

    bid = double(contractRows.option_bid);
    ask = double(contractRows.option_ask);
    strike = double(contractRows.strike);
    mid = (bid+ask)/2;

    relativeSpread = (ask-bid)./mid;

    T = double(contractRows.time_to_expiry_days)/365;

    optionType = upper(string(contractRows.option_type));

    isCall = optionType == "C" | optionType == "CALL";
    isPut = optionType == "P" | optionType == "PUT";

    validType = isCall | isPut;

    intrinsic = NaN(height(contractRows),1);

    intrinsic(isCall) = max(F-strike(isCall),0);
    intrinsic(isPut) = max(strike(isPut)-F,0);

    timeValue = mid-intrinsic;

    valid = ...
        isfinite(bid) & ...
        isfinite(ask) & ...
        isfinite(strike) & ...
        isfinite(mid) & ...
        isfinite(T) & ...
        isfinite(relativeSpread) & ...
        isfinite(timeValue) & ...
        validType & ...
        bid >= 0 & ...
        ask >= bid & ...
        mid > 0 & ...
        strike > 0 & ...
        T > 0 & ...
        relativeSpread <= maxRelativeSpread & ...
        timeValue > minTimeValue;

    candidateRows = contractRows(valid,:);

    if isempty(candidateRows)
        error('No hedge options satisfy the spread and time-value filters.');
    end

    candidateMid = ...
        (double(candidateRows.option_bid)+ ...
         double(candidateRows.option_ask))/2;

    candidateStrike = double(candidateRows.strike);

    candidateT = ...
        double(candidateRows.time_to_expiry_days)/365;

    candidateType = upper(string(candidateRows.option_type));

    candidateIV = NaN(height(candidateRows),1);
    candidateVega = NaN(height(candidateRows),1);

    for i = 1:height(candidateRows)

        if candidateType(i) == "C" || candidateType(i) == "CALL"
            type = 'Call';
        elseif candidateType(i) == "P" || candidateType(i) == "PUT"
            type = 'Put';
        else
            continue;
        end

        try

            sigma = impliedVol( ...
                candidateMid(i),F,candidateStrike(i), ...
                candidateT(i),type);

            if ~isfinite(sigma) || sigma <= minHedgeIV
                continue;
            end

            d1 = (log(F/candidateStrike(i)) + ...
                0.5*sigma^2*candidateT(i))/ ...
                (sigma*sqrt(candidateT(i)));

            vega = F*normpdf(d1)*sqrt(candidateT(i));

            if isfinite(vega) && vega > 0
                candidateIV(i) = sigma;
                candidateVega(i) = vega;
            end

        catch
            continue;
        end

    end

    validGreeks = ...
        isfinite(candidateIV) & ...
        candidateIV > minHedgeIV & ...
        isfinite(candidateVega) & ...
        candidateVega > 0;

    candidateRows = candidateRows(validGreeks,:);
    candidateIV = candidateIV(validGreeks);
    candidateVega = candidateVega(validGreeks);

    if isempty(candidateRows)
        error('No hedge options have a valid implied volatility and Vega.');
    end

    [bestVega,bestIndex] = max(candidateVega);
    selectedIndex = bestIndex;

    previousTicker = string(previousTicker);

    previousIndex = find( ...
        string(candidateRows.option_ticker) == previousTicker,1);

    previousRetained = false;

    if ~isempty(previousIndex)

        previousVega = candidateVega(previousIndex);

        if previousVega >= vegaPersistence*bestVega
            selectedIndex = previousIndex;
            previousRetained = true;
        end

    end

    selectedOption = candidateRows(selectedIndex,:);

    selectionInfo = struct();

    selectionInfo.selectedTicker = ...
        string(selectedOption.option_ticker);

    selectionInfo.selectedIV = candidateIV(selectedIndex);
    selectionInfo.selectedVega = candidateVega(selectedIndex);

    selectionInfo.bestAvailableVega = bestVega;
    selectionInfo.bestAvailableTicker = ...
        string(candidateRows.option_ticker(bestIndex));

    selectionInfo.previousTicker = previousTicker;
    selectionInfo.previousRetained = previousRetained;

    selectionInfo.persistenceThreshold = vegaPersistence;
    selectionInfo.numberOfCandidates = height(candidateRows);

    selectionInfo.timeValueThreshold = minTimeValue;
    selectionInfo.minimumIV = minHedgeIV;
    selectionInfo.maximumRelativeSpread = maxRelativeSpread;

end


function option = findCurrentOptionQuote(optionsToday,contractCode,ticker)

    matchingRows = optionsToday( ...
        string(optionsToday.future_contract_code) == string(contractCode) & ...
        string(optionsToday.option_ticker) == string(ticker),:);

    if isempty(matchingRows)
        error(['Cannot close previous option position: no current-day ', ...
            'quote found for ticker %s. No stale price will be used.'], ...
            char(string(ticker)));
    end

    if height(matchingRows) ~= 1
        error(['Expected exactly one current-day quote for ticker %s. ', ...
            'Found %d rows.'], ...
            char(string(ticker)),height(matchingRows));
    end

    option = matchingRows(1,:);

end


function validateOptionQuote(bid,ask,ticker)

    if ~isfinite(bid) || ~isfinite(ask) || ...
       bid <= 0 || ask < bid
        error(['Invalid current-day bid-ask quote for previous ', ...
            'option ticker %s.'],char(string(ticker)));
    end

end


function price = executionPrice(orderQuantity,bid,ask)

    if orderQuantity > 0
        price = ask;
    elseif orderQuantity < 0
        price = bid;
    else
        price = NaN;
    end

end


function cost = transactionCostFromQuote( ...
    orderQuantity,bid,ask,contractMultiplier)

    if orderQuantity == 0
        cost = 0;
        return;
    end

    validateOptionQuote(bid,ask,"transaction-cost calculation");

    cost = abs(orderQuantity)*(ask-bid)/2*contractMultiplier;

end


function [delta,vega,sigma] = calculateOptionGreeks(option,F)

    bid = double(option.option_bid);
    ask = double(option.option_ask);
    K = double(option.strike);

    T = double(option.time_to_expiry_days)/365;

    mid = (bid+ask)/2;

    optionType = upper(string(option.option_type));

    if optionType == "C" || optionType == "CALL"
        optionType = "Call";
    elseif optionType == "P" || optionType == "PUT"
        optionType = "Put";
    else
        error('Invalid hedge option type.');
    end

    if ~isfinite(T) || T <= 0 || ...
       ~isfinite(mid) || mid <= 0 || ...
       ~isfinite(K) || K <= 0
        error('Invalid hedge option inputs.');
    end

    sigma = impliedVol(mid,F,K,T,char(optionType));

    if ~isfinite(sigma) || sigma <= 0
        error('Unable to calculate hedge option implied volatility.');
    end

    d1 = (log(F/K)+0.5*sigma^2*T)/(sigma*sqrt(T));

    vega = F*normpdf(d1)*sqrt(T);

    if optionType == "Call"
        delta = normcdf(d1);
    else
        delta = normcdf(d1)-1;
    end

end
