function sigma = impliedVol(price,F,K,T,type)

    objective = @(s) black76(F,K,T,s,type) - price;

    lower = 1e-6;
    upper = 5;

    if objective(lower)*objective(upper) > 0
        sigma = NaN;
        return
    end

    sigma = fzero(objective,[lower upper]);

end

% solving: Black76(F,K,T,sigma) - P_mkt = 0