
%% ============================================================
%  PHASE 7 - INDEPENDENT PNL VALIDATION
%  FREQUENCY 10 DAYS
%  ============================================================

fprintf('\n');
fprintf('============================================================\n');
fprintf('PHASE 7 - INDEPENDENT PNL VALIDATION: FREQUENCY 10\n');
fprintf('============================================================\n');

%% 1. LOAD BACKTEST RESULTS

frequencyIndex = 4;

D = backtestDiagnosticsByFrequency{frequencyIndex};
R = backtestResultsByFrequency{frequencyIndex};

n = height(R);
notional = 1e6;

dates = R.Date;
structureValue = R.StructureValue;
SOFR = D.marketData.SOFR;

%% 2. INDEPENDENT STRUCTURE PNL

independentStructurePnL = zeros(n,1);

for t = 2:n

    independentStructurePnL(t) = ...
        (structureValue(t)-structureValue(t-1))*notional;

end

structureError = ...
    independentStructurePnL-R.StructurePnL;

fprintf('\n--- STRUCTURE PNL ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentStructurePnL));

fprintf('Recorded total:    %.10f\n', ...
    sum(R.StructurePnL));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(structureError)));

%% 3. INDEPENDENT INTEREST AND CASH RECONSTRUCTION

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
        R.FuturePnL_Executable(t) + ...
        R.OptionPnL_Executable(t) + ...
        independentInterest(t) - ...
        R.TransactionCosts_Executable(t);

    cash = cash+independentDailyPnL(t);

    independentCash(t) = cash;

end

interestError = ...
    independentInterest-R.Interest_Executable;

fprintf('\n--- INTEREST ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentInterest));

fprintf('Recorded total:    %.10f\n', ...
    sum(R.Interest_Executable));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(interestError)));

%% 4. DAILY PNL RECONCILIATION

dailyPnLError = ...
    independentDailyPnL-R.DailyPnL_Executable;

fprintf('\n--- DAILY PNL ---\n');

fprintf('Independent total: %.10f\n', ...
    sum(independentDailyPnL));

fprintf('Recorded total:    %.10f\n', ...
    sum(R.DailyPnL_Executable));

fprintf('Maximum daily error: %.12f\n', ...
    max(abs(dailyPnLError)));

%% 5. CUMULATIVE PNL AND CASH BALANCE

independentCumulativePnL = cumsum(independentDailyPnL);

cumulativeError = ...
    independentCumulativePnL-R.CumulativePnL_Executable;

cashError = ...
    independentCash-R.CumulativePnL_Executable;

fprintf('\n--- CUMULATIVE PNL / CASH ---\n');

fprintf('Independent final cash: %.10f\n', ...
    independentCash(end));

fprintf('Recorded final PNL:     %.10f\n', ...
    R.CumulativePnL_Executable(end));

fprintf('Maximum cumulative error: %.12f\n', ...
    max(abs(cumulativeError)));

fprintf('Maximum cash error: %.12f\n', ...
    max(abs(cashError)));

%% 6. FINAL LIQUIDATION

fprintf('\n--- FINAL LIQUIDATION ---\n');

disp('Final executable positions:');

disp(array2table( ...
    D.heldExecutablePositions(end,:), ...
    'VariableNames', ...
    {'FutureApr','FutureMay','OptionApr','OptionMay'}));

fprintf('Final date: %s\n',datestr(dates(end)));

fprintf('Final day is rebalance date: %d\n', ...
    D.isRebalanceDate(end));

fprintf('Final theoretical PNL: %.2f\n', ...
    R.CumulativePnL_Theoretical(end));

fprintf('Final executable PNL: %.2f\n', ...
    R.CumulativePnL_Executable(end));

%% 7. FINAL VALIDATION SUMMARY

fprintf('\n=== VALIDATION SUMMARY ===\n');

tolerance = 1e-6;

checks = [
    max(abs(structureError)) < tolerance
    max(abs(interestError)) < tolerance
    max(abs(dailyPnLError)) < tolerance
    max(abs(cumulativeError)) < tolerance
    max(abs(cashError)) < tolerance
    all(abs(D.heldExecutablePositions(end,:)) < tolerance)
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
