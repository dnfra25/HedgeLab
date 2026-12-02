
%% HEDGING LAB - TASKS 2 TO 7
% Daily calibration and pricing; Task 7 compares 1, 2, 5 and 10 trading-day
% hedge rebalancing frequencies.
%
% Required external functions must be on the MATLAB path:
% impliedVol, black76, calibrateSmile, estimateCorrelation,
% basketPricer, hedge_strategy, hedging_backtest.
%
% Task 2: Initial implied volatility calibration and smile fitting.
% Task 3: Expanding-window correlation estimation.
% Task 4: Asian basket pricing and Monte Carlo diagnostics.
% Task 5: Zero-cost Asian collar.
% Task 6: Initial automatic hedge.
% Task 7: Daily recalibration and multi-frequency backtest.
%
% The detailed independent fixing and payoff checks are performed
% separately using the external validation scripts.

clc;
clear;
close all;

%% ============================================================
%  DATA
%  ============================================================

options = parquetread("unpivoted_bid_offer_train_clean.parquet");

futures1 = readtable( ...
    "COJ21_COZ22_historical_series.xlsx",'Sheet',"COJ21");

futures2 = readtable( ...
    "COJ21_COZ22_historical_series.xlsx",'Sheet',"COZ22"); %#ok<NASGU>

initialDate = datetime(2020,1,6);
calibrationDate = initialDate;

%% ============================================================
%  TASK 2 - INITIAL IMPLIED VOLATILITY AND SMILE CALIBRATION
%  ============================================================

optionsApr21 = options( ...
    string(options.future_contract_code) == "COJ21" & ...
    options.date == calibrationDate,:);

optionsMay21 = options( ...
    string(options.future_contract_code) == "COK21" & ...
    options.date == calibrationDate,:);

optionsSelected = [optionsApr21;optionsMay21];

%% Liquidity filtering

% Bid-ask midpoint
optionsSelected.mid = ...
    (optionsSelected.option_bid+optionsSelected.option_ask)/2;

% Calculate relative bid-ask spread
% relativespread = (ask-bid)/[(ask+bid)/2]

optionsSelected.relative_spread = ...
    (optionsSelected.option_ask-optionsSelected.option_bid) ./ ...
    optionsSelected.mid;

% Remove invalid quotes before calculating implied volatilities

valid = ...
    isfinite(optionsSelected.option_bid) & ...
    isfinite(optionsSelected.option_ask) & ...
    optionsSelected.option_bid > 0 & ...
    optionsSelected.option_ask >= optionsSelected.option_bid & ...
    isfinite(optionsSelected.relative_spread) & ...
    optionsSelected.relative_spread <= 0.20 & ...
    optionsSelected.strike > 0 & ...
    optionsSelected.time_to_expiry_days > 0 & ...
    optionsSelected.underlying_settlement > 0;

optionsClean = optionsSelected(valid,:);

% The liquidity threshold is 20% of the midpoint.
% The initial sample is reduced from approximately 40 observations
% to 28 observations.

fprintf('\nTASK 2 - DATA FILTERING\n');
fprintf('Initial observations: %d\n',height(optionsSelected));
fprintf('Retained observations: %d\n',height(optionsClean));
fprintf('Removed observations: %d\n', ...
    height(optionsSelected)-height(optionsClean));

%% Market price reference: midpoint versus settlement

% For implied-volatility calibration, we use the midpoint of the observed
% bid and ask quotes as the reference market price.
%
% On the initial calibration date, settlement prices and mid-prices
% exhibit negligible differences across the retained observations.
% The midpoint is therefore used as the market-price reference.

if ismember('settlement_price',optionsClean.Properties.VariableNames)

    settlementDifference = ...
        abs(optionsClean.mid-optionsClean.settlement_price);

    validSettlementDifference = ...
        isfinite(settlementDifference);

    if any(validSettlementDifference)

        fprintf('\nMIDPOINT VS SETTLEMENT PRICE\n');

        fprintf('Maximum absolute difference: %.6f\n', ...
            max(settlementDifference(validSettlementDifference)));

        fprintf('Mean absolute difference: %.6f\n', ...
            mean(settlementDifference(validSettlementDifference)));

    end

end

%% Option price bounds

% Black-76 undiscounted bounds:
% Call: max(F-K,0) <= C <= F
% Put:  max(K-F,0) <= P <= K
%
% We check the retained observations before calculating implied
% volatilities. The bounds are diagnostic and are not an additional
% liquidity filter.

F = double(optionsClean.underlying_settlement);
K = double(optionsClean.strike);
marketPrice = double(optionsClean.mid);

isCall = string(optionsClean.option_type) == "Call";
isPut = string(optionsClean.option_type) == "Put";

lowerBound = NaN(height(optionsClean),1);
upperBound = NaN(height(optionsClean),1);

lowerBound(isCall) = max(F(isCall)-K(isCall),0);
upperBound(isCall) = F(isCall);

lowerBound(isPut) = max(K(isPut)-F(isPut),0);
upperBound(isPut) = K(isPut);

validBounds = ...
    isfinite(F) & F > 0 & ...
    (isCall | isPut) & ...
    marketPrice > lowerBound & ...
    marketPrice < upperBound;

fprintf('\nOPTION PRICE BOUNDS\n');
fprintf('Observations within bounds: %d / %d\n', ...
    sum(validBounds),numel(validBounds));

%% Extract implied volatility

optionsClean.T = ...
    double(optionsClean.time_to_expiry_days)/365;

optionsClean.implied_vol = NaN(height(optionsClean),1);

for i = 1:height(optionsClean)

    optionsClean.implied_vol(i) = impliedVol( ...
        optionsClean.mid(i), ...
        optionsClean.underlying_settlement(i), ...
        optionsClean.strike(i), ...
        optionsClean.T(i), ...
        char(string(optionsClean.option_type(i))));

end

if any(~isfinite(optionsClean.implied_vol))
    error('Non-finite implied volatilities detected after calibration.');
end

% American-style ICE options are approximated using the
% undiscounted European Black-76 formula.
%
% No explicit early-exercise premium adjustment is applied.
% This is a modelling approximation adopted consistently for
% implied-volatility extraction and subsequent pricing.

%% Separate April and May smiles

optionsClean.x = log( ...
    double(optionsClean.strike)./ ...
    double(optionsClean.underlying_settlement));

apr = optionsClean( ...
    string(optionsClean.future_contract_code) == "COJ21",:);

may = optionsClean( ...
    string(optionsClean.future_contract_code) == "COK21",:);

%% Quadratic and cubic fits

[pApr2,rmseApr2] = calibrateSmile( ...
    apr.x,apr.implied_vol,2);

[pMay2,rmseMay2] = calibrateSmile( ...
    may.x,may.implied_vol,2);

[pApr3,rmseApr3] = calibrateSmile( ...
    apr.x,apr.implied_vol,3);

[pMay3,rmseMay3] = calibrateSmile( ...
    may.x,may.implied_vol,3);

fprintf('\nINITIAL SMILE CALIBRATION\n');

fprintf('April21 RMSE quadratic/cubic: %.4f / %.4f vol points\n', ...
    100*rmseApr2,100*rmseApr3);

fprintf('May21 RMSE quadratic/cubic: %.4f / %.4f vol points\n', ...
    100*rmseMay2,100*rmseMay3);

%% Plot calibrated smiles

figure('Name','Initial implied volatility smiles');

subplot(1,2,1);

scatter(apr.x,100*apr.implied_vol,'filled');
hold on;

xg = linspace(min(apr.x),max(apr.x),200);

plot(xg,100*polyval(pApr2,xg),'b--');
plot(xg,100*polyval(pApr3,xg),'r-');

title('April 2021');
xlabel('Log-moneyness');
ylabel('Implied volatility (%)');

legend('Market','Quadratic','Cubic');
grid on;

subplot(1,2,2);

scatter(may.x,100*may.implied_vol,'filled');
hold on;

xg = linspace(min(may.x),max(may.x),200);

plot(xg,100*polyval(pMay2,xg),'b--');
plot(xg,100*polyval(pMay3,xg),'r-');

title('May 2021');
xlabel('Log-moneyness');
ylabel('Implied volatility (%)');

legend('Market','Quadratic','Cubic');
grid on;

%% Evaluate fitted volatilities

% Predicted implied volatilities - Quadratic

apr.fitted_vol2 = polyval(pApr2,apr.x);
may.fitted_vol2 = polyval(pMay2,may.x);

% Predicted implied volatilities - Cubic

apr.fitted_vol3 = polyval(pApr3,apr.x);
may.fitted_vol3 = polyval(pMay3,may.x);

% RMSE - Quadratic

rmseApr2 = sqrt(mean((apr.implied_vol-apr.fitted_vol2).^2));
rmseMay2 = sqrt(mean((may.implied_vol-may.fitted_vol2).^2));

% RMSE - Cubic

rmseApr3 = sqrt(mean((apr.implied_vol-apr.fitted_vol3).^2));
rmseMay3 = sqrt(mean((may.implied_vol-may.fitted_vol3).^2));

fprintf('\nFINAL SMILE FIT COMPARISON\n');

fprintf('April: quadratic %.4f, cubic %.4f\n', ...
    rmseApr2*100,rmseApr3*100);

fprintf('May:   quadratic %.4f, cubic %.4f\n', ...
    rmseMay2*100,rmseMay3*100);

%% ============================================================
%  TASK 3 - EXPANDING-WINDOW CORRELATION
%  ============================================================

% Both contracts represent Brent crude oil, just with different
% delivery months.
%
% They are exposed to many of the same market factors, such as oil
% supply, global demand, geopolitical developments and economic
% conditions.
%
% Therefore, their daily returns are expected to be highly correlated.
% However, correlation near 1 does not mean their prices or percentage
% returns are identical. They can have different volatilities and
% respond differently to changes in the futures curve.

futuresApr21 = options( ...
    string(options.future_contract_code) == "COJ21", ...
    {'date','underlying_settlement'});

futuresMay21 = options( ...
    string(options.future_contract_code) == "COK21", ...
    {'date','underlying_settlement'});

futuresApr21 = unique(futuresApr21,'rows');
futuresMay21 = unique(futuresMay21,'rows');

% Match the two futures by date

futuresHist = innerjoin( ...
    futuresApr21,futuresMay21,'Keys','date');

% Sort chronologically

futuresHist = sortrows(futuresHist,'date');

%% Re-estimate correlation at each calibration date

calibrationDates = sort(unique(options.date));

rhoHistory = NaN(numel(calibrationDates),1);

for i = 1:numel(calibrationDates)

    rho = estimateCorrelation( ...
        futuresHist,calibrationDates(i));

    % Initial assumption when historical data is insufficient

    if ~isfinite(rho)
        rho = 0.99;
    end

    rhoHistory(i) = max(-0.999,min(0.999,rho));

end

%% Plot correlation evolution

correlationResults = table( ...
    calibrationDates,rhoHistory, ...
    'VariableNames',{'Date','Correlation'});

figure('Name','Expanding-window correlation');

plot(correlationResults.Date, ...
    correlationResults.Correlation, ...
    'LineWidth',1.5);

xlabel('Calibration date');
ylabel('Estimated correlation');

title('COJ21 vs COK21 expanding-window correlation');

ylim([0.95 1.001]);
grid on;

exportgraphics(gcf,'correlation_evolution.png', ...
    'Resolution',300);

%% ============================================================
%  TASK 4 - ASIAN BASKET PRICING
%  ============================================================

%% Basket pricing - fixing dates

fixingDates = ...
    (datetime(2021,2,1):caldays(1):datetime(2021,2,28))';

% Remove Saturdays and Sundays

fixingDates = fixingDates( ...
    weekday(fixingDates) ~= 1 & ...
    weekday(fixingDates) ~= 7);

N = numel(fixingDates);

disp(fixingDates);

%% April / May fixing allocation

expiryApr = fixingDates(end);

lastFixingApr = fixingDates(end-2);

% Up to and including the third-to-last fixing day,
% the Asian basket is allocated to the April contract.
% The remaining fixing dates are allocated to the May contract.
%
% This allocation must be checked against the exact roll rule
% in Annex B of the assignment.

fixingDatesApr = fixingDates( ...
    fixingDates <= lastFixingApr);

fixingDatesMay = fixingDates( ...
    fixingDates > lastFixingApr);

n1 = numel(fixingDatesApr);
n2 = numel(fixingDatesMay);

w1 = n1/N;
w2 = n2/N;

thetaApr = days(fixingDatesApr-calibrationDate)/365;
thetaMay = days(fixingDatesMay-calibrationDate)/365;

% Time remaining from the calibration date to the kth fixing date
% in years, theta_k = t_k - t.

fprintf('\nASIAN FIXING STRUCTURE\n');
fprintf('Total fixing dates: %d\n',N);
fprintf('April21 fixing dates: %d\n',n1);
fprintf('May21 fixing dates: %d\n',n2);
fprintf('April21 weight: %.6f\n',w1);
fprintf('May21 weight: %.6f\n',w2);

%% Monte Carlo basket pricing

F1 = apr.underlying_settlement(1);
F2 = may.underlying_settlement(1);

rho0 = rhoHistory( ...
    calibrationDates == calibrationDate);

if isempty(rho0) || ~isfinite(rho0)
    rho0 = 0.99;
end

M = 500000;
discountFactor = 1;
seed = 42;

Kcall = 78;

%% Standard Monte Carlo

[callPriceMC,callSEMC] = basketPricer( ...
    F1,F2,pApr3,pMay3,rho0, ...
    thetaApr,thetaMay,Kcall, ...
    'Call',M,discountFactor,seed,false);

CI_MC = [ ...
    callPriceMC-1.96*callSEMC, ...
    callPriceMC+1.96*callSEMC];

%% Antithetic Monte Carlo

[callPriceAV,callSEAV] = basketPricer( ...
    F1,F2,pApr3,pMay3,rho0, ...
    thetaApr,thetaMay,Kcall, ...
    'Call',M,discountFactor,seed,true);

CI_AV = [ ...
    callPriceAV-1.96*callSEAV, ...
    callPriceAV+1.96*callSEAV];

%% Standard / antithetic comparison

fprintf('\nTASK 4 - BASKET CALL\n');

fprintf('\nStandard Monte Carlo:\n');

fprintf('Basket call price: %.6f\n',callPriceMC);
fprintf('Standard error: %.6f\n',callSEMC);

fprintf('95%% CI: [%.6f, %.6f]\n', ...
    CI_MC(1),CI_MC(2));

fprintf('\nAntithetic Monte Carlo:\n');

fprintf('Basket call price: %.6f\n',callPriceAV);
fprintf('Standard error: %.6f\n',callSEAV);

fprintf('95%% CI: [%.6f, %.6f]\n', ...
    CI_AV(1),CI_AV(2));

% Discount factor = 1.

%% Variance reduction efficiency

SEreduction = 100*(1-callSEAV/callSEMC);

VRF = (callSEMC/callSEAV)^2;

varianceReduction = 100*(1-1/VRF);

fprintf('\nMONTE CARLO VARIANCE REDUCTION\n');

fprintf('SE reduction: %.2f%%\n',SEreduction);
fprintf('Variance reduction factor: %.4f\n',VRF);
fprintf('Variance reduction: %.2f%%\n',varianceReduction);

%% Optional Monte Carlo diagnostics

% These checks can be computationally expensive.
% Enable them when a full pricing validation is required.

runMonteCarloDiagnostics = false;

if runMonteCarloDiagnostics

    %% Monte Carlo convergence

    Mgrid = [10000,50000,100000,250000,500000];

    priceGrid = zeros(size(Mgrid));
    SEGrid = zeros(size(Mgrid));

    for i = 1:numel(Mgrid)

        [priceGrid(i),SEGrid(i)] = basketPricer( ...
            F1,F2,pApr3,pMay3,rho0, ...
            thetaApr,thetaMay,Kcall, ...
            'Call',Mgrid(i),discountFactor,seed,true);

    end

    CI_lower = priceGrid-1.96*SEGrid;
    CI_upper = priceGrid+1.96*SEGrid;

    convergenceResults = table( ...
        Mgrid',priceGrid',SEGrid', ...
        CI_lower',CI_upper', ...
        'VariableNames', ...
        {'M','Price','SE','CI_Lower','CI_Upper'});

    disp(convergenceResults);

    %% Price convergence

    figure('Name','Monte Carlo price convergence');

    errorbar(Mgrid,priceGrid,1.96*SEGrid,'o-');

    set(gca,'XScale','log');

    xlabel('Number of simulations');
    ylabel('Basket call price (USD/barrel)');

    title('Monte Carlo price convergence');

    yline(priceGrid(end),'--','500k estimate');

    grid on;

    %% Standard error convergence

    figure('Name','Monte Carlo standard error convergence');

    loglog(Mgrid,SEGrid,'o-');
    hold on;

    SE_theoretical = ...
        SEGrid(1)*sqrt(Mgrid(1)./Mgrid);

    loglog(Mgrid,SE_theoretical,'--');

    xlabel('Number of simulations');
    ylabel('Standard error');

    title('Monte Carlo standard error convergence');

    legend('Empirical SE','Theoretical rate M^{-1/2}');

    grid on;

    %% Empirical convergence rate

    pConvergence = polyfit(log(Mgrid),log(SEGrid),1);

    fprintf('Empirical convergence slope: %.4f\n', ...
        pConvergence(1));

    fprintf('Theoretical convergence slope: -0.5\n');

    %% Vanilla Monte Carlo validation against Black-76
    %
    % The original validation block tested the April underlying.
    % It is retained here as a separate optional diagnostic.
    %
    % The basket is reduced to one underlying and one fixing date,
    % for which the analytical Black-76 formula is available.

    Tgrid = [0.25,0.5,0.75,1];

    Ktest = F1;
    Mtest = 100000;

    xtest = log(Ktest/F1);
    sigmaTest = polyval(pApr3,xtest);

    priceBlack = zeros(size(Tgrid));
    priceMC = zeros(size(Tgrid));
    SEMC = zeros(size(Tgrid));

    for i = 1:numel(Tgrid)

        Ttest = Tgrid(i);

        priceBlack(i) = black76( ...
            F1,Ktest,Ttest,sigmaTest,'Call');

        [priceMC(i),SEMC(i)] = basketPricer( ...
            F1,F2,pApr3,pMay3,rho0, ...
            Ttest,[],Ktest,'Call', ...
            Mtest,discountFactor,seed,true);

    end

    CI_lower = priceMC-1.96*SEMC;
    CI_upper = priceMC+1.96*SEMC;

    absoluteError = abs(priceMC-priceBlack);

    insideCI = ...
        priceBlack >= CI_lower & ...
        priceBlack <= CI_upper;

    resultsBlack = table( ...
        Tgrid',priceBlack',priceMC', ...
        absoluteError',SEMC',CI_lower',CI_upper',insideCI', ...
        'VariableNames', ...
        {'T','Black76','MC','Error','SE', ...
        'CI_Lower','CI_Upper','InsideCI'});

    disp(resultsBlack);

    figure('Name','Monte Carlo validation against Black-76');

    plot(Tgrid,priceBlack,'k-','LineWidth',1.5);
    hold on;

    errorbar(Tgrid,priceMC,1.96*SEMC,'ro');

    xlabel('Maturity (years)');
    ylabel('Option price (USD/barrel)');

    legend('Black-76','Monte Carlo (95% CI)');

    title('Monte Carlo validation against Black-76');

    grid on;

end

%% ============================================================
%  TASK 5 - ZERO-COST COLLAR
%  ============================================================

% Market maker sells the collar to the client:
% long Put(Kput), short Call(Kcall).

callPrice = callPriceAV;

% Define the objective function:
%
% h(K) = P(K) - C(78)
%
% The zero-cost strike satisfies h(K) = 0.

h = @(K) basketPricer( ...
    F1,F2,pApr3,pMay3,rho0, ...
    thetaApr,thetaMay,K, ...
    'Put',M,discountFactor,seed,true) ...
    - callPrice;

Kput = fzero(h,[40,70]);

%% Integer strike selection

% Compare neighbouring integer strikes.
% This is more precise than simply rounding the continuous root.

Kcandidates = unique([floor(Kput),ceil(Kput)]);

roundedPutPrices = zeros(size(Kcandidates));
roundedResiduals = zeros(size(Kcandidates));

for j = 1:numel(Kcandidates)

    roundedPutPrices(j) = basketPricer( ...
        F1,F2,pApr3,pMay3,rho0, ...
        thetaApr,thetaMay,Kcandidates(j), ...
        'Put',M,discountFactor,seed,true);

    roundedResiduals(j) = ...
        1e6*(roundedPutPrices(j)-callPrice);

    fprintf('\nStrike: %.0f\n',Kcandidates(j));

    fprintf('Put price: %.6f\n',roundedPutPrices(j));

    fprintf('Residual collar value: %.2f USD\n', ...
        roundedResiduals(j));

end

[~,bestRoundedIdx] = min(abs(roundedResiduals));

KputRounded = Kcandidates(bestRoundedIdx);

putPrice = roundedPutPrices(bestRoundedIdx);

collarPrice = 1e6*(putPrice-callPrice);

fprintf('\nTASK 5 - ZERO-COST COLLAR\n');

fprintf('Continuous zero-cost put strike: %.6f\n',Kput);

fprintf('Selected integer put strike: %.0f\n',KputRounded);

fprintf('Call strike: %.2f\n',Kcall);

fprintf('Residual collar value: %.2f USD\n',collarPrice);

fprintf('Strike with minimum absolute residual: %.0f\n', ...
    KputRounded);

%% Optional smile validation at collar strikes

if runMonteCarloDiagnostics

    Favg = w1*F1+w2*F2;

    xPut = log(Kput/Favg);
    xPutRounded = log(KputRounded/Favg);
    xCall = log(Kcall/Favg);

    fprintf('\nSMILE VALIDATION\n');

    fprintf('Continuous put log-moneyness: %.4f\n',xPut);
    fprintf('Rounded put log-moneyness: %.4f\n',xPutRounded);
    fprintf('Call log-moneyness: %.4f\n',xCall);

    fprintf('April smile range: [%.4f, %.4f]\n', ...
        min(apr.x),max(apr.x));

    fprintf('May smile range: [%.4f, %.4f]\n', ...
        min(may.x),max(may.x));

    fprintf('April put volatility: %.4f\n', ...
        polyval(pApr3,xPutRounded));

    fprintf('April call volatility: %.4f\n', ...
        polyval(pApr3,xCall));

    fprintf('May put volatility: %.4f\n', ...
        polyval(pMay3,xPutRounded));

    fprintf('May call volatility: %.4f\n', ...
        polyval(pMay3,xCall));

    xCollar = [xPut;xPutRounded;xCall];

    insideApr = ...
        xCollar >= min(apr.x) & ...
        xCollar <= max(apr.x);

    insideMay = ...
        xCollar >= min(may.x) & ...
        xCollar <= max(may.x);

    smileResults = table( ...
        [Kput;KputRounded;Kcall], ...
        xCollar,insideApr,insideMay, ...
        'VariableNames', ...
        {'Strike','LogMoneyness','InsideApril','InsideMay'});

    disp(smileResults);

    xgrid = linspace( ...
        min([apr.x;may.x;xPut;xPutRounded;xCall]), ...
        max([apr.x;may.x;xPut;xPutRounded;xCall]),200);

    figure('Name','Smile validation at collar strikes');

    scatter(apr.x,100*apr.implied_vol,'b');
    hold on;

    scatter(may.x,100*may.implied_vol,'r');

    plot(xgrid,100*polyval(pApr3,xgrid),'b-');
    plot(xgrid,100*polyval(pMay3,xgrid),'r-');

    xline(xPut,'k--','Continuous put');
    xline(xPutRounded,'k:','Rounded put');
    xline(xCall,'k--','Call');

    xlabel('Log-moneyness');
    ylabel('Implied volatility (%)');

    legend('April market','May market', ...
        'April cubic','May cubic');

    title('Smile validation at collar strikes');

    grid on;

end

%% ============================================================
%  TASK 6 - INITIAL AUTOMATIC HEDGING STRATEGY
%  ============================================================

fprintf('\n============================================================\n');
fprintf('TASK 6 - INITIAL AUTOMATIC HEDGING STRATEGY\n');
fprintf('============================================================\n');

fprintf('Valuation date: %s\n',datestr(initialDate));

fprintf('Asian collar: Long Put / Short Call\n');

fprintf('Put strike: %.2f USD/bbl\n',KputRounded);

fprintf('Call strike: %.2f USD/bbl\n',Kcall);

fprintf('Portfolio notional: %.0f barrels\n',1e6);

%% Market data

marketData = struct();

marketData.options = options;

%% Model data

% Use antithetic Monte Carlo consistently with the initial collar
% valuation and the backtest.

modelData = struct( ...
    'pApr',pApr3, ...
    'pMay',pMay3, ...
    'rho',rho0, ...
    'thetaApr',thetaApr, ...
    'thetaMay',thetaMay, ...
    'M',M, ...
    'D',discountFactor, ...
    'seed',seed, ...
    'useAntithetic',true);

%% Portfolio data

portfolioData = struct( ...
    'valuationDate',initialDate, ...
    'Kput',KputRounded, ...
    'Kcall',Kcall);

%% Hedge parameters

parameters = struct();

parameters.notional = 1e6;

parameters.futureContractSize = 1000;
parameters.optionContractSize = 1000;

parameters.rebalanceFrequency = 1;

parameters.deltaBump = 0.01;
parameters.volBump = 0.001;

parameters.maxRelativeSpread = 0.20;
parameters.minTimeValue = 0.01;
parameters.minHedgeIV = 0.001;

parameters.hedgeVegaPersistence = 0.70;

parameters.aprOptionCloseDate = datetime(2021,2,23);

parameters.aprContractCode = "COJ21";
parameters.mayContractCode = "COK21";

parameters.includeTransactionCosts = true;

%% Initial hedge calculation

[hedgePositions,hedgeOrders,hedgeGreeks,diagnostics] = ...
    hedge_strategy( ...
        marketData,modelData,portfolioData,parameters,true); %#ok<ASGLU>

fprintf('\nINITIAL HEDGE RESULTS\n');

fprintf('Initial hedge transaction costs: %.2f USD\n', ...
    diagnostics.totalTransactionCost);

fprintf('Initial residual risk:\n');

disp(diagnostics.residualRisk);

fprintf('Hedge matrix condition number: %.6f\n', ...
    diagnostics.conditionNumber);

fprintf('\nInitial hedge positions:\n');

disp(hedgePositions);

fprintf('\nInitial hedge orders:\n');

disp(hedgeOrders);

%% ============================================================
%  TASK 7 - IN-SAMPLE BACKTEST: FREQUENCY COMPARISON
%  ============================================================

fprintf('\n============================================================\n');
fprintf('TASK 7 - IN-SAMPLE BACKTEST: REBALANCING FREQUENCIES\n');
fprintf('============================================================\n');

backtestStart = datetime(2020,1,6);
backtestEnd = datetime(2021,2,26);

backtestDates = sort(unique(futures1.date( ...
    futures1.date >= backtestStart & ...
    futures1.date <= backtestEnd)));

fprintf('Backtest start: %s\n',datestr(backtestDates(1)));

fprintf('Backtest end: %s\n',datestr(backtestDates(end)));

fprintf('Trading observations: %d\n',numel(backtestDates));

%% Backtest parameters

% Use identical simulation settings and random seed for every frequency.
% A fixed seed also provides common random numbers across the four runs.
%
% The initial valuation uses M = 500,000 simulations.
% The daily backtest uses M = 20,000 to reduce computational time.
% This difference should be disclosed as a computational compromise.

backtestParameters = parameters;

backtestParameters.M = 20000;
backtestParameters.D = discountFactor;
backtestParameters.seed = seed;
backtestParameters.useAntithetic = true;

backtestParameters.plotResults = false;

rebalanceFrequencies = [1 2 5 10];

nFrequencies = numel(rebalanceFrequencies);

backtestResultsByFrequency = cell(nFrequencies,1);
backtestSummaryByFrequency = cell(nFrequencies,1);
backtestDiagnosticsByFrequency = cell(nFrequencies,1);

%% Run backtest for each rebalancing frequency

for i = 1:nFrequencies

    freq = rebalanceFrequencies(i);

    fprintf('\n\n******** REBALANCING FREQUENCY: %d TRADING DAY(S) ********\n', ...
        freq);

    backtestParameters.rebalanceFrequency = freq;

    [backtestResultsByFrequency{i}, ...
     backtestSummaryByFrequency{i}, ...
     backtestDiagnosticsByFrequency{i}] = ...
        hedging_backtest( ...
            options,futures1,KputRounded,Kcall,backtestParameters);

end

%% ============================================================
%  TASK 7 - SUMMARY TABLE
%  ============================================================

Frequency = rebalanceFrequencies(:);

MSE_Theoretical = zeros(nFrequencies,1);
MSE_Executable = zeros(nFrequencies,1);

TotalPnL_Theoretical = zeros(nFrequencies,1);
TotalPnL_Executable = zeros(nFrequencies,1);

TransactionCosts_Theoretical = zeros(nFrequencies,1);
TransactionCosts_Executable = zeros(nFrequencies,1);

Turnover_Theoretical = zeros(nFrequencies,1);
Turnover_Executable = zeros(nFrequencies,1);

MeanResidualRisk_Theoretical = zeros(nFrequencies,1);
MeanResidualRisk_Executable = zeros(nFrequencies,1);

RebalanceDates = zeros(nFrequencies,1);

for i = 1:nFrequencies

    s = backtestSummaryByFrequency{i};

    MSE_Theoretical(i) = ...
        s.meanSquaredDailyPnL_Theoretical;

    MSE_Executable(i) = ...
        s.meanSquaredDailyPnL_Executable;

    TotalPnL_Theoretical(i) = ...
        s.totalPnL_Theoretical;

    TotalPnL_Executable(i) = ...
        s.totalPnL_Executable;

    TransactionCosts_Theoretical(i) = ...
        s.totalTransactionCosts_Theoretical;

    TransactionCosts_Executable(i) = ...
        s.totalTransactionCosts_Executable;

    Turnover_Theoretical(i) = ...
        s.totalTurnover_Theoretical;

    Turnover_Executable(i) = ...
        s.totalTurnover_Executable;

    MeanResidualRisk_Theoretical(i) = ...
        s.meanResidualRiskNorm_Theoretical;

    MeanResidualRisk_Executable(i) = ...
        s.meanResidualRiskNorm_Executable;

    RebalanceDates(i) = ...
        s.numberOfRebalanceDates;

end

frequencyComparison = table( ...
    Frequency,RebalanceDates, ...
    MSE_Theoretical,MSE_Executable, ...
    TotalPnL_Theoretical,TotalPnL_Executable, ...
    TransactionCosts_Theoretical,TransactionCosts_Executable, ...
    Turnover_Theoretical,Turnover_Executable, ...
    MeanResidualRisk_Theoretical,MeanResidualRisk_Executable);

fprintf('\nFREQUENCY COMPARISON\n');

disp(frequencyComparison);

%% ============================================================
%  TASK 7 - COMPARATIVE PLOTS
%  ============================================================

%% Cumulative executable PnL

figure('Name','Task 7 - Cumulative executable PnL');

hold on;

for i = 1:nFrequencies

    r = backtestResultsByFrequency{i};

    plot(r.Date,r.CumulativePnL_Executable, ...
        'LineWidth',1.2, ...
        'DisplayName',sprintf('%d-day rebalance', ...
        rebalanceFrequencies(i)));

end

grid on;

xlabel('Date');
ylabel('Cumulative PnL (USD)');

title('Cumulative PnL - Executable Hedge');

legend('Location','best');

%% Squared executable daily PnL

figure('Name','Task 7 - Squared executable daily PnL');

hold on;

for i = 1:nFrequencies

    r = backtestResultsByFrequency{i};

    plot(r.Date,r.DailyPnL_Executable.^2, ...
        'LineWidth',1.0, ...
        'DisplayName',sprintf('%d-day rebalance', ...
        rebalanceFrequencies(i)));

end

grid on;

xlabel('Date');
ylabel('Squared daily PnL (USD^2)');

title('Squared Daily PnL - Executable Hedge');

legend('Location','best');

%% MSE comparison

figure('Name','Task 7 - MSE comparison');

bar(Frequency,[MSE_Theoretical,MSE_Executable]);

xlabel('Rebalancing frequency (trading days)');
ylabel('Mean squared daily PnL (USD^2)');

title('Mean Squared Daily PnL by Rebalancing Frequency');

legend('Theoretical','Executable','Location','best');

grid on;

%% ============================================================
%  TASK 7 - SAVE OUTPUTS
%  ============================================================

save('task7_frequency_comparison.mat', ...
    'rebalanceFrequencies', ...
    'frequencyComparison', ...
    'backtestResultsByFrequency', ...
    'backtestSummaryByFrequency', ...
    'backtestDiagnosticsByFrequency', ...
    'Kput','KputRounded','Kcall', ...
    'callPriceMC','callSEMC', ...
    'callPriceAV','callSEAV', ...
    'pApr2','pMay2','pApr3','pMay3', ...
    'rhoHistory','correlationResults');

writetable(frequencyComparison, ...
    'task7_frequency_comparison.csv');

fprintf('\nTask 7 completed. Results saved to:\n');

fprintf('  task7_frequency_comparison.mat\n');
fprintf('  task7_frequency_comparison.csv\n');

%% ============================================================
%  INDEPENDENT PNL VALIDATION - FREQUENCY 10
%  ============================================================

fprintf('\n============================================================\n');
fprintf('INDEPENDENT PNL VALIDATION: FREQUENCY 10\n');
fprintf('============================================================\n');

frequencyIndex = 4;

D10 = backtestDiagnosticsByFrequency{frequencyIndex};
R10 = backtestResultsByFrequency{frequencyIndex};

n = height(R10);

notional = 1e6;

dates = R10.Date;

structureValue = R10.StructureValue;

SOFR = D10.marketData.SOFR;

%% 1. INDEPENDENT STRUCTURE PNL

independentStructurePnL = zeros(n,1);

for t = 2:n

    independentStructurePnL(t) = ...
        (structureValue(t)-structureValue(t-1))*notional;

end

structureError = ...
    independentStructurePnL-R10.StructurePnL;

fprintf('\n--- STRUCTURE PNL ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentStructurePnL));

fprintf('Recorded total:    %.10f\n', ...
    sum(R10.StructurePnL));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(structureError)));

%% 2. INDEPENDENT INTEREST AND CASH RECONSTRUCTION

independentInterest = zeros(n,1);
independentDailyPnL = zeros(n,1);
independentCash = zeros(n,1);

cash = 0;

for t = 1:n

    if t > 1

        dayFraction = days(dates(t)-dates(t-1))/360;

        independentInterest(t) = ...
            cash*(SOFR(t-1)/100)*dayFraction;

    end

    independentDailyPnL(t) = ...
        independentStructurePnL(t) + ...
        R10.FuturePnL_Executable(t) + ...
        R10.OptionPnL_Executable(t) + ...
        independentInterest(t) - ...
        R10.TransactionCosts_Executable(t);

    cash = cash+independentDailyPnL(t);

    independentCash(t) = cash;

end

interestError = ...
    independentInterest-R10.Interest_Executable;

fprintf('\n--- INTEREST ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentInterest));

fprintf('Recorded total:    %.10f\n', ...
    sum(R10.Interest_Executable));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(interestError)));

%% 3. DAILY PNL RECONCILIATION

dailyPnLError = ...
    independentDailyPnL-R10.DailyPnL_Executable;

fprintf('\n--- DAILY PNL ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentDailyPnL));

fprintf('Recorded total:    %.10f\n', ...
    sum(R10.DailyPnL_Executable));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(dailyPnLError)));

%% 4. CUMULATIVE PNL AND CASH BALANCE

independentCumulativePnL = cumsum(independentDailyPnL);

cumulativeError = ...
    independentCumulativePnL-R10.CumulativePnL_Executable;

cashError = ...
    independentCash-R10.CumulativePnL_Executable;

fprintf('\n--- CUMULATIVE PNL / CASH ---\n');

fprintf('Independent final cash: %.10f\n', ...
    independentCash(end));

fprintf('Recorded final PNL:     %.10f\n', ...
    R10.CumulativePnL_Executable(end));

fprintf('Maximum cumulative error: %.12f\n', ...
    max(abs(cumulativeError)));

fprintf('Maximum cash error: %.12f\n', ...
    max(abs(cashError)));

%% 5. FINAL LIQUIDATION

fprintf('\n--- FINAL LIQUIDATION ---\n');

disp('Final executable positions:');

disp(array2table( ...
    D10.heldExecutablePositions(end,:), ...
    'VariableNames', ...
    {'FutureApr','FutureMay','OptionApr','OptionMay'}));

fprintf('Final date: %s\n',datestr(dates(end)));

fprintf('Final day is rebalance date: %d\n', ...
    D10.isRebalanceDate(end));

fprintf('Final theoretical PNL: %.2f\n', ...
    R10.CumulativePnL_Theoretical(end));

fprintf('Final executable PNL: %.2f\n', ...
    R10.CumulativePnL_Executable(end));

%% 6. FINAL VALIDATION SUMMARY

fprintf('\n=== VALIDATION SUMMARY ===\n');

tolerance = 1e-6;

checks = [
    max(abs(structureError)) < tolerance
    max(abs(interestError)) < tolerance
    max(abs(dailyPnLError)) < tolerance
    max(abs(cumulativeError)) < tolerance
    max(abs(cashError)) < tolerance
    all(abs(D10.heldExecutablePositions(end,:)) < tolerance)
];

labels = [
    "Structure PNL"
    "Interest"
    "Daily PNL"
    "Cumulative PNL"
    "Cash reconciliation"
    "Final liquidation"
];

for k = 1:numel(checks)

    if checks(k)
        status = "PASS";
    else
        status = "FAIL";
    end

    fprintf('%-25s : %s\n',labels(k),status);

end

if all(checks)

    fprintf('\nALL VALIDATION CHECKS PASSED.\n');

else

    fprintf('\nVALIDATION REQUIRES FURTHER INVESTIGATION.\n');

end

fprintf('\n============================================================\n');
fprintf('END OF INDEPENDENT PNL VALIDATION\n');
fprintf('============================================================\n');
