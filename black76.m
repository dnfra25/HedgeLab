function price = black76(F,K,T,sigma,type)

    d1 = (log(F/K) + 0.5*sigma^2*T) / (sigma*sqrt(T));
    d2 = d1 - sigma*sqrt(T);

    if strcmpi(type,'Call')
        price = F*normcdf(d1) - K*normcdf(d2);

    elseif strcmpi(type,'Put')
        price = K*normcdf(-d2) - F*normcdf(-d1);

    else
        error('Invalid option type');
    end

end