
function rho = estimateCorrelation(futuresHist,calibrationDate)

historicalPrices = futuresHist( ...
    futuresHist.date <= calibrationDate, :);

historicalPrices = sortrows(historicalPrices, 'date');

Fapr = historicalPrices.underlying_settlement_futuresApr21;
Fmay = historicalPrices.underlying_settlement_futuresMay21;

rApr = diff(log(Fapr));
rMay = diff(log(Fmay));

valid = isfinite(rApr) & isfinite(rMay);

rApr = rApr(valid);
rMay = rMay(valid);

if numel(rApr) < 20
    rho = NaN;
    return;
end

rho = corr(rApr, rMay);

end
