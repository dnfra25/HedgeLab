
%% ============================================================
%  INDEPENDENT VALIDATION - ASIAN FIXING SCHEDULE
%  ============================================================

fprintf('\n============================================================\n');
fprintf('ASIAN FIXING SCHEDULE VALIDATION\n');
fprintf('============================================================\n');

D = backtestDiagnosticsByFrequency{4};

%% 1. EXPECTED FIXING CALENDAR

expectedFixingDates = ...
    (datetime(2021,2,1):caldays(1):datetime(2021,2,26))';

expectedFixingDates = expectedFixingDates( ...
    ~ismember(weekday(expectedFixingDates),[1 7]));

expectedFixingDates = expectedFixingDates(:);

actualFixingDates = D.fixingDates(:);

%% 2. CALENDAR VALIDATION

fprintf('\n--- FIXING CALENDAR ---\n');

fprintf('Expected fixing dates: %d\n', ...
    numel(expectedFixingDates));

fprintf('Actual fixing dates:   %d\n', ...
    numel(actualFixingDates));

calendarMatch = isequal( ...
    actualFixingDates,expectedFixingDates);

fprintf('Calendar match: %d\n',calendarMatch);

%% 3. APRIL / MAY ALLOCATION

expectedLastAprFixing = datetime(2021,2,24);

expectedAprDates = expectedFixingDates( ...
    expectedFixingDates <= expectedLastAprFixing);

expectedMayDates = expectedFixingDates( ...
    expectedFixingDates > expectedLastAprFixing);

actualAprDates = D.fixingDatesApr(:);
actualMayDates = D.fixingDatesMay(:);

aprMatch = isequal(actualAprDates,expectedAprDates);
mayMatch = isequal(actualMayDates,expectedMayDates);

fprintf('\n--- CONTRACT ALLOCATION ---\n');

fprintf('Expected Apr21 fixings: %d\n', ...
    numel(expectedAprDates));

fprintf('Actual Apr21 fixings:   %d\n', ...
    numel(actualAprDates));

fprintf('Expected May21 fixings: %d\n', ...
    numel(expectedMayDates));

fprintf('Actual May21 fixings:   %d\n', ...
    numel(actualMayDates));

fprintf('Apr21 allocation match: %d\n',aprMatch);
fprintf('May21 allocation match: %d\n',mayMatch);

%% 4. FIXING PRICE VALIDATION

fprintf('\n--- FIXING PRICES ---\n');

aprPrices = D.fixingPricesApr(:);
mayPrices = D.fixingPricesMay(:);

aprPricesValid = ...
    numel(aprPrices)==numel(actualAprDates) && ...
    all(isfinite(aprPrices)) && ...
    all(aprPrices>0);

mayPricesValid = ...
    numel(mayPrices)==numel(actualMayDates) && ...
    all(isfinite(mayPrices)) && ...
    all(mayPrices>0);

fprintf('Apr21 prices valid: %d\n',aprPricesValid);
fprintf('May21 prices valid: %d\n',mayPricesValid);

%% 5. FIXING PRICE SUMMARY

fprintf('\n--- FIXING PRICE SUMMARY ---\n');

fprintf('Apr21 average: %.6f\n',mean(aprPrices));
fprintf('May21 average: %.6f\n',mean(mayPrices));

allFixingPrices = [aprPrices;mayPrices];

fprintf('Combined fixing average: %.6f\n', ...
    mean(allFixingPrices));

%% 6. FINAL VALIDATION

checks = [
    calendarMatch
    aprMatch
    mayMatch
    aprPricesValid
    mayPricesValid
];

labels = [
    "Fixing calendar"
    "Apr21 allocation"
    "May21 allocation"
    "Apr21 fixing prices"
    "May21 fixing prices"
];

fprintf('\n--- VALIDATION SUMMARY ---\n');

for k = 1:numel(checks)

    if checks(k)
        status = "PASS";
    else
        status = "FAIL";
    end

    fprintf('%-25s : %s\n',labels(k),status);

end

if all(checks)
    fprintf('\nALL FIXING CHECKS PASSED.\n');
else
    fprintf('\nFIXING VALIDATION FAILED.\n');
end

fprintf('\n============================================================\n');
