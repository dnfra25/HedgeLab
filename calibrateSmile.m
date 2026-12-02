function [p, rmse] = calibrateSmile(x, impliedVol, degree)

    p = polyfit(x, impliedVol, degree);

    fittedVol = polyval(p, x);

    rmse = sqrt(mean((impliedVol - fittedVol).^2));

end