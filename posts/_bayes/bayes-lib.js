// bayes-lib.js — shared, dependency-free math for the {ojs} explorers of the
// "Bayesian statistics from the ground up" blog series.
//
// Import from a post's {ojs} cell:
//   import {probToOdds, betaPdf} from "../_bayes/bayes-lib.js"
// Tests: node posts/_bayes/bayes-lib.test.mjs  (reference values computed in R)
//
// Every function is pure except the samplers, which take an explicit rng
// (see makeRng) so that a fixed seed reproduces a chain exactly.

// ---------------------------------------------------------------------------
// Odds and discrete Bayes (post 1)
// ---------------------------------------------------------------------------

export function probToOdds(p) {
  return p / (1 - p);
}

export function oddsToProb(o) {
  return o === Infinity ? 1 : o / (1 + o);
}

// Bayes factors of a binary test result for "condition present":
// BF+ = P(+ | present) / P(+ | absent) = sens / (1 - spec)
// BF- = P(- | present) / P(- | absent) = (1 - sens) / spec
export function bfFromSensSpec(sens, spec) {
  return { bfPos: sens / (1 - spec), bfNeg: (1 - sens) / spec };
}

export function posteriorOdds(priorOdds, bf) {
  return priorOdds * bf;
}

// Convenience: prior probability and BF in, posterior probability out.
export function posteriorProb(priorProb, bf) {
  return oddsToProb(posteriorOdds(probToOdds(priorProb), bf));
}

// ---------------------------------------------------------------------------
// Special functions
// ---------------------------------------------------------------------------

// Lanczos approximation (g = 7, n = 9); relative error ~1e-15 for x > 0.
const LANCZOS = [
  0.99999999999980993, 676.5203681218851, -1259.1392167224028,
  771.32342877765313, -176.61502916214059, 12.507343278686905,
  -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7,
];

export function logGamma(x) {
  if (x < 0.5) {
    // reflection: Gamma(x) Gamma(1 - x) = pi / sin(pi x)
    return Math.log(Math.PI / Math.abs(Math.sin(Math.PI * x))) - logGamma(1 - x);
  }
  x -= 1;
  let a = LANCZOS[0];
  const t = x + 7.5;
  for (let i = 1; i < 9; i++) a += LANCZOS[i] / (x + i);
  return 0.5 * Math.log(2 * Math.PI) + (x + 0.5) * Math.log(t) - t + Math.log(a);
}

export function logBeta(a, b) {
  return logGamma(a) + logGamma(b) - logGamma(a + b);
}

// Continued fraction for the regularized incomplete beta (Numerical Recipes, betacf).
function betaContFrac(x, a, b) {
  const MAXIT = 500, EPS = 1e-14, FPMIN = 1e-300;
  const qab = a + b, qap = a + 1, qam = a - 1;
  let c = 1, d = 1 - (qab * x) / qap;
  if (Math.abs(d) < FPMIN) d = FPMIN;
  d = 1 / d;
  let h = d;
  for (let m = 1; m <= MAXIT; m++) {
    const m2 = 2 * m;
    let aa = (m * (b - m) * x) / ((qam + m2) * (a + m2));
    d = 1 + aa * d; if (Math.abs(d) < FPMIN) d = FPMIN;
    c = 1 + aa / c; if (Math.abs(c) < FPMIN) c = FPMIN;
    d = 1 / d; h *= d * c;
    aa = (-(a + m) * (qab + m) * x) / ((a + m2) * (qap + m2));
    d = 1 + aa * d; if (Math.abs(d) < FPMIN) d = FPMIN;
    c = 1 + aa / c; if (Math.abs(c) < FPMIN) c = FPMIN;
    d = 1 / d;
    const del = d * c;
    h *= del;
    if (Math.abs(del - 1) < EPS) break;
  }
  return h;
}

// ---------------------------------------------------------------------------
// Beta distribution (post 2)
// ---------------------------------------------------------------------------

export function betaPdf(x, a, b) {
  if (x < 0 || x > 1) return 0;
  if (x === 0) return a < 1 ? Infinity : a === 1 ? 1 / Math.exp(logBeta(a, b)) : 0;
  if (x === 1) return b < 1 ? Infinity : b === 1 ? 1 / Math.exp(logBeta(a, b)) : 0;
  return Math.exp((a - 1) * Math.log(x) + (b - 1) * Math.log1p(-x) - logBeta(a, b));
}

export function betaCdf(x, a, b) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  const front = Math.exp(a * Math.log(x) + b * Math.log1p(-x) - logBeta(a, b));
  return x < (a + 1) / (a + b + 2)
    ? (front * betaContFrac(x, a, b)) / a
    : 1 - (front * betaContFrac(1 - x, b, a)) / b;
}

// Bisection: slow but monotone and robust for every a, b > 0.
export function betaQuantile(p, a, b) {
  if (p <= 0) return 0;
  if (p >= 1) return 1;
  let lo = 0, hi = 1;
  for (let i = 0; i < 100; i++) {
    const mid = (lo + hi) / 2;
    if (betaCdf(mid, a, b) < p) lo = mid; else hi = mid;
  }
  return (lo + hi) / 2;
}

// Conjugate update: Beta(a, b) prior, k successes in n trials.
export function betaBinomialUpdate(a, b, k, n) {
  return { a: a + k, b: b + n - k };
}

// Marginal probability of k successes in n trials under a Beta(a, b) prior on the
// success probability: p(Y) = choose(n, k) B(a + k, b + n - k) / B(a, b) (post 2).
export function betaBinomialMarginal(a, b, k, n) {
  const logChoose = logGamma(n + 1) - logGamma(k + 1) - logGamma(n - k + 1);
  return Math.exp(logChoose + logBeta(a + k, b + n - k) - logBeta(a, b));
}

// Binomial probability of k successes in n trials with success probability p.
export function binomialPmf(k, n, p) {
  if (p === 0) return k === 0 ? 1 : 0;
  if (p === 1) return k === n ? 1 : 0;
  const logChoose = logGamma(n + 1) - logGamma(k + 1) - logGamma(n - k + 1);
  return Math.exp(logChoose + k * Math.log(p) + (n - k) * Math.log1p(-p));
}

// ---------------------------------------------------------------------------
// Normal and logistic (posts 3, 4, 6, 7)
// ---------------------------------------------------------------------------

export function normalPdf(x, mean = 0, sd = 1) {
  const z = (x - mean) / sd;
  return Math.exp(-0.5 * z * z) / (sd * Math.sqrt(2 * Math.PI));
}

export function normalLogPdf(x, mean = 0, sd = 1) {
  const z = (x - mean) / sd;
  return -0.5 * z * z - Math.log(sd) - 0.5 * Math.log(2 * Math.PI);
}

// Complementary error function (Numerical Recipes erfcc; fractional error < 1.2e-7).
function erfc(x) {
  const z = Math.abs(x);
  const t = 1 / (1 + 0.5 * z);
  const r = t * Math.exp(
    -z * z - 1.26551223 + t * (1.00002368 + t * (0.37409196 + t * (0.09678418 +
    t * (-0.18628806 + t * (0.27886807 + t * (-1.13520398 + t * (1.48851587 +
    t * (-0.82215223 + t * 0.17087277))))))))
  );
  return x >= 0 ? r : 2 - r;
}

export function normalCdf(x, mean = 0, sd = 1) {
  return 0.5 * erfc(-(x - mean) / (sd * Math.SQRT2));
}

// Acklam's rational approximation; relative error < 1.2e-9.
export function normalQuantile(p, mean = 0, sd = 1) {
  if (p <= 0) return -Infinity;
  if (p >= 1) return Infinity;
  const a = [-3.969683028665376e1, 2.209460984245205e2, -2.759285104469687e2,
    1.38357751867269e2, -3.066479806614716e1, 2.506628277459239];
  const b = [-5.447609879822406e1, 1.615858368580409e2, -1.556989798598866e2,
    6.680131188771972e1, -1.328068155288572e1];
  const c = [-7.784894002430293e-3, -3.223964580411365e-1, -2.400758277161838,
    -2.549732539343734, 4.374664141464968, 2.938163982698783];
  const d = [7.784695709041462e-3, 3.224671290700398e-1, 2.445134137142996,
    3.754408661907416];
  const pLow = 0.02425;
  let z;
  if (p < pLow) {
    const q = Math.sqrt(-2 * Math.log(p));
    z = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  } else if (p <= 1 - pLow) {
    const q = p - 0.5, r = q * q;
    z = ((((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q) /
        (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
  } else {
    const q = Math.sqrt(-2 * Math.log(1 - p));
    z = -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) /
         ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  return mean + sd * z;
}

export function plogis(x) {
  return 1 / (1 + Math.exp(-x));
}

export function qlogis(p) {
  return Math.log(p / (1 - p));
}

// Conjugate normal-normal update with known standard error:
// prior mu ~ N(mu0, sd0), observed estimate xbar with standard error se.
export function normalNormalPosterior(mu0, sd0, xbar, se) {
  const precPrior = 1 / (sd0 * sd0), precData = 1 / (se * se);
  const prec = precPrior + precData;
  return { mean: (mu0 * precPrior + xbar * precData) / prec, sd: Math.sqrt(1 / prec) };
}

// Savage–Dickey density ratio for a point null at `nullValue` nested in the
// normal-normal model: BF01 = posterior density / prior density at the null.
export function savageDickeyBF01(mu0, sd0, xbar, se, nullValue = 0) {
  const post = normalNormalPosterior(mu0, sd0, xbar, se);
  return normalPdf(nullValue, post.mean, post.sd) / normalPdf(nullValue, mu0, sd0);
}

// Exact leave-one-out expected log predictive density for y_i ~ N(mu, sigma),
// sigma known, prior mu ~ N(mu0, sd0). sd0 = 0 gives the fixed-mu model
// (mu = mu0), the constrained model of a nested comparison (post 7).
// se follows loo's convention: sqrt(n * var(pointwise)).
export function elpdNormalKnownSigma(y, sigma, mu0, sd0) {
  const n = y.length;
  const sum = y.reduce((s, v) => s + v, 0);
  const pointwise = y.map((yi) => {
    if (sd0 === 0) return normalLogPdf(yi, mu0, sigma);
    const prec = 1 / (sd0 * sd0) + (n - 1) / (sigma * sigma);
    const mean = (mu0 / (sd0 * sd0) + (sum - yi) / (sigma * sigma)) / prec;
    return normalLogPdf(yi, mean, Math.sqrt(sigma * sigma + 1 / prec));
  });
  const elpd = pointwise.reduce((s, v) => s + v, 0);
  const m = elpd / n;
  const v = pointwise.reduce((s, x) => s + (x - m) ** 2, 0) / (n - 1);
  return { elpd, se: Math.sqrt(n * v), pointwise };
}

// ---------------------------------------------------------------------------
// Random numbers and samplers (post 5)
// ---------------------------------------------------------------------------

// Seeded generator (mulberry32) with a Box–Muller normal.
export function makeRng(seed = 1) {
  let s = seed >>> 0;
  let spare = null;
  const uniform = () => {
    s = (s + 0x6d2b79f5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const normal = () => {
    if (spare !== null) { const z = spare; spare = null; return z; }
    let u = 0;
    while (u === 0) u = uniform();
    const v = uniform();
    const r = Math.sqrt(-2 * Math.log(u));
    spare = r * Math.sin(2 * Math.PI * v);
    return r * Math.cos(2 * Math.PI * v);
  };
  return { uniform, normal };
}

// One random-walk Metropolis step. x: array of coordinates; logp: x -> log density
// (unnormalized is fine); isotropic normal proposal with SD stepSize.
export function metropolisStep(x, logp, stepSize, rng) {
  const proposal = x.map((xi) => xi + stepSize * rng.normal());
  const logAlpha = logp(proposal) - logp(x);
  const accepted = Math.log(rng.uniform()) < logAlpha;
  return { x: accepted ? proposal : x, accepted, proposal };
}

// Leapfrog integrator for Hamiltonian dynamics with unit mass matrix.
// Returns the end point, end momentum, and the path of positions (for drawing).
export function leapfrog(x, p, gradLogp, eps, L) {
  let xs = x.slice();
  let g = gradLogp(xs);
  let ps = p.map((pi, i) => pi + 0.5 * eps * g[i]);
  const path = [xs.slice()];
  for (let step = 0; step < L; step++) {
    xs = xs.map((xi, i) => xi + eps * ps[i]);
    path.push(xs.slice());
    g = gradLogp(xs);
    const w = step === L - 1 ? 0.5 * eps : eps;
    ps = ps.map((pi, i) => pi + w * g[i]);
  }
  return { x: xs, p: ps, path };
}

// One HMC transition: fresh N(0, I) momentum, L leapfrog steps, Metropolis
// correction on the Hamiltonian. energyError > ~1000 is what Stan calls a divergence.
export function hmcStep(x, logp, gradLogp, eps, L, rng) {
  const p0 = x.map(() => rng.normal());
  const kinetic = (p) => 0.5 * p.reduce((s, v) => s + v * v, 0);
  const H0 = -logp(x) + kinetic(p0);
  const lf = leapfrog(x, p0, gradLogp, eps, L);
  const H1 = -logp(lf.x) + kinetic(lf.p);
  const energyError = H1 - H0;
  const accepted = Number.isFinite(H1) && Math.log(rng.uniform()) < -energyError;
  return { x: accepted ? lf.x : x, accepted, path: lf.path, energyError };
}

// Target for the post 5 explorer: bivariate standard normal with correlation rho.
export function corrNormal2D(rho) {
  const k = 1 / (1 - rho * rho);
  return {
    logp: ([a, b]) => -0.5 * k * (a * a - 2 * rho * a * b + b * b),
    grad: ([a, b]) => [-k * (a - rho * b), -k * (b - rho * a)],
  };
}

// ---------------------------------------------------------------------------
// Chain summaries (post 5)
// ---------------------------------------------------------------------------

export function acceptanceRate(acceptedFlags) {
  if (acceptedFlags.length === 0) return NaN;
  return acceptedFlags.reduce((s, a) => s + (a ? 1 : 0), 0) / acceptedFlags.length;
}

export function lag1Autocorr(series) {
  const n = series.length;
  const m = series.reduce((s, v) => s + v, 0) / n;
  let num = 0, den = 0;
  for (let i = 0; i < n; i++) {
    const d = series[i] - m;
    den += d * d;
    if (i > 0) num += d * (series[i - 1] - m);
  }
  return num / den;
}

// Effective sample size under an AR(1) approximation: n (1 - r1) / (1 + r1).
// A teaching approximation; Stan/posterior use the full autocorrelation sum.
export function essAR1(n, r1) {
  return (n * (1 - r1)) / (1 + r1);
}
