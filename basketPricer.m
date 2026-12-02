
function [price, SE] = basketPricer( ...
    F1,F2,pApr,pMay,rho, ...
    thetaApr,thetaMay,K,type,M,D,seed,useAntithetic, ...
    realizedApr,realizedMay)

    if nargin < 12
        seed = 42;
    end

    if nargin < 13
        useAntithetic = false;
    end

    if nargin < 14
        realizedApr = [];
    end

    if nargin < 15
        realizedMay = [];
    end

    thetaApr = thetaApr(:);
    thetaMay = thetaMay(:);

    realizedApr = realizedApr(:);
    realizedMay = realizedMay(:);

    if ~isscalar(F1) || ~isfinite(F1) || F1 <= 0 || ...
       ~isscalar(F2) || ~isfinite(F2) || F2 <= 0 || ...
       ~isscalar(K) || ~isfinite(K) || K <= 0

        error('Futures prices and strike must be positive and finite.');

    end

    if any(~isfinite(thetaApr)) || any(thetaApr <= 0) || ...
       any(~isfinite(thetaMay)) || any(thetaMay <= 0)

        error('Future fixing times must be positive and finite.');

    end

    if any(~isfinite(realizedApr)) || any(realizedApr <= 0) || ...
       any(~isfinite(realizedMay)) || any(realizedMay <= 0)

        error('Realized fixing prices must be positive and finite.');

    end

    if ~isscalar(rho) || ~isfinite(rho) || abs(rho) > 1

        error('Invalid correlation.');

    end

    if ~isscalar(D) || ~isfinite(D) || D <= 0

        error('Invalid discount factor.');

    end

    if ~isscalar(M) || ~isfinite(M) || M <= 0 || M ~= floor(M)

        error('M must be a positive integer.');

    end

    if ~isscalar(useAntithetic)

        error('useAntithetic must be a scalar logical value.');

    end

    if useAntithetic && mod(M,2) ~= 0

        error('M must be even when antithetic variates are used.');

    end

    n1 = numel(thetaApr) + numel(realizedApr);
    n2 = numel(thetaMay) + numel(realizedMay);

    N = n1 + n2;

    if N == 0

        error('No fixing observations available.');

    end

    nFutureApr = numel(thetaApr);
    nFutureMay = numel(thetaMay);

    nFuture = nFutureApr + nFutureMay;

    if nFuture > 0

        w1Future = nFutureApr/nFuture;
        w2Future = nFutureMay/nFuture;

        FavgFuture = w1Future*F1 + w2Future*F2;

        x = log(K/FavgFuture);

    end

    if nFutureApr > 0

        sigma1 = polyval(pApr,x);

        if ~isfinite(sigma1) || sigma1 <= 0

            error('Invalid Apr21 implied volatility.');

        end

    else

        sigma1 = 0;

    end

    if nFutureMay > 0

        sigma2 = polyval(pMay,x);

        if ~isfinite(sigma2) || sigma2 <= 0

            error('Invalid May21 implied volatility.');

        end

    else

        sigma2 = 0;

    end

    if nFuture == 0

        realizedSum = sum(realizedApr) + sum(realizedMay);

        A = realizedSum/N;

        if strcmpi(type,'Call')

            payoff = max(A-K,0);

        elseif strcmpi(type,'Put')

            payoff = max(K-A,0);

        else

            error('Invalid option type.');

        end

        price = D*payoff;

        SE = 0;

        return;

    end

    theta = [thetaApr; thetaMay];

    asset = [ ...
        ones(nFutureApr,1); ...
        2*ones(nFutureMay,1)];

    [theta,order] = sort(theta);

    asset = asset(order);

    dt = diff([0; theta]);

    if any(dt < 0)

        error('Invalid fixing time sequence.');

    end

    rng(seed);

    if useAntithetic

        Z1 = randn(M/2,nFuture);
        Z2 = randn(M/2,nFuture);

        Z1 = [Z1; -Z1];
        Z2 = [Z2; -Z2];

    else

        Z1 = randn(M,nFuture);
        Z2 = randn(M,nFuture);

    end

    epsilon1 = Z1;

    epsilon2 = rho*Z1 + sqrt(1-rho^2)*Z2;

    W1 = cumsum(epsilon1 .* sqrt(dt'),2);

    W2 = cumsum(epsilon2 .* sqrt(dt'),2);

    F1paths = F1 .* exp( ...
        -0.5*sigma1^2*theta' + sigma1*W1);

    F2paths = F2 .* exp( ...
        -0.5*sigma2^2*theta' + sigma2*W2);

    simulatedFixings = zeros(M,nFuture);

    for j = 1:nFuture

        if asset(j) == 1

            simulatedFixings(:,j) = F1paths(:,j);

        else

            simulatedFixings(:,j) = F2paths(:,j);

        end

    end

    realizedSum = sum(realizedApr) + sum(realizedMay);

    A = (realizedSum + sum(simulatedFixings,2))/N;

    if strcmpi(type,'Call')

        payoff = max(A-K,0);

    elseif strcmpi(type,'Put')

        payoff = max(K-A,0);

    else

        error('Invalid option type.');

    end

    if useAntithetic

        pairedPayoff = ( ...
            payoff(1:M/2) + payoff(M/2+1:M))/2;

        price = D*mean(pairedPayoff);

        SE = D*std(pairedPayoff)/sqrt(M/2);

    else

        price = D*mean(payoff);

        SE = D*std(payoff)/sqrt(M);

    end

end
