// Tests for bayes-lib.js. Run: node posts/_bayes/bayes-lib.test.mjs
// Every reference value was computed in R 4.6.1 (session 0, 2026-11-05);
// the R expression is in the comment next to each assertion.

import assert from "node:assert/strict";
import * as B from "./bayes-lib.js";

let passed = 0;
const failures = [];
function test(name, fn) {
  try { fn(); passed++; console.log(`ok    ${name}`); }
  catch (e) { failures.push(name); console.log(`FAIL  ${name}\n      ${e.message}`); }
}
function near(actual, expected, tol, label = "") {
  assert.ok(Math.abs(actual - expected) <= tol,
    `${label} expected ${expected} ± ${tol}, got ${actual}`);
}

// --- Lucerne Statistik I, Übung 5/6 ---------------------------------------

test("COVID item: negative test, prev .10, sens .90, spec .99 -> 1.11 %", () => {
  const { bfNeg } = B.bfFromSensSpec(0.9, 0.99);
  // R: 0.1*0.1/(0.1*0.1+0.9*0.99) = 0.01109877913
  near(B.posteriorProb(0.1, bfNeg), 0.01109877913, 1e-10);
});

test("Exam item: prior odds 4 x BF 3 -> 92.3 %", () => {
  // R: 12/13 = 0.9230769231
  near(B.oddsToProb(B.posteriorOdds(4, 3)), 0.9230769231, 1e-10);
});

test("Sleep item: BF = dnorm/dnorm = 1.432, posterior 13.73 % (13.5 % only with BF rounded to 1.4)", () => {
  // R: dnorm(6.5, 6.2, sqrt(.4)) / dnorm(6.5, 7.1, sqrt(.5)) = 1.431999581
  const bf = B.normalPdf(6.5, 6.2, Math.sqrt(0.4)) / B.normalPdf(6.5, 7.1, Math.sqrt(0.5));
  near(bf, 1.431999581, 1e-9, "BF");
  // R: po <- bf/9; po/(1+po) = 0.137269904
  near(B.posteriorProb(0.1, bf), 0.137269904, 1e-9, "posterior");
  // The question file's 13.5 % comes from multiplying by the rounded BF 1.4.
  near(B.posteriorProb(0.1, 1.4), 0.135, 5e-4, "rounded-BF posterior");
});

test("probToOdds / oddsToProb round-trip; prior .1 -> odds 1/9", () => {
  near(B.probToOdds(0.1), 1 / 9, 1e-15);
  for (const p of [0.001, 0.25, 0.5, 0.9]) near(B.oddsToProb(B.probToOdds(p)), p, 1e-14);
});

// --- Beta-binomial (Rouder & Morey, 2017) ---------------------------------

test("Beta(2.5, 1) + 7 of 10 -> Beta(9.5, 4)", () => {
  assert.deepEqual(B.betaBinomialUpdate(2.5, 1, 7, 10), { a: 9.5, b: 4 });
});

test("Updating factor 2.0 at theta = .75 and 0.07 at theta = .30", () => {
  const uf = (t) => B.betaPdf(t, 9.5, 4) / B.betaPdf(t, 2.5, 1);
  // R: dbeta(.75, 9.5, 4) / dbeta(.75, 2.5, 1) = 1.993785203
  near(uf(0.75), 1.993785203, 1e-8, "UF(.75)");
  // R: dbeta(.30, 9.5, 4) / dbeta(.30, 2.5, 1) = 0.07170879122
  near(uf(0.30), 0.07170879122, 1e-9, "UF(.30)");
});

test("Ratio form: p(Y | theta) / p(Y) equals the updating factor (post 2)", () => {
  // R: choose(10, 7) * beta(9.5, 4) / beta(2.5, 1) = 0.1255312194
  const pY = B.betaBinomialMarginal(2.5, 1, 7, 10);
  near(pY, 0.1255312194, 1e-9, "p(Y), Beta(2.5, 1)");
  // R: dbinom(7, 10, .75) / pY = 1.993785203 (same as dbeta(.75, 9.5, 4) / dbeta(.75, 2.5, 1))
  near(B.binomialPmf(7, 10, 0.75) / pY, 1.993785203, 1e-8, "ratio at .75");
  // R: 1/11 = 0.09090909091 (uniform prior: every outcome of 10 flips equally likely)
  near(B.betaBinomialMarginal(1, 1, 7, 10), 0.09090909091, 1e-10, "p(Y), uniform");
  // R: choose(60, 13) * beta(13.5, 47.5) / beta(.5, .5) = 0.01272036651
  near(B.betaBinomialMarginal(0.5, 0.5, 13, 60), 0.01272036651, 1e-10, "p(Y), Beta(.5, .5)");
});

test("binomialPmf against R dbinom", () => {
  near(B.binomialPmf(7, 10, 0.5), 0.1171875, 1e-12, "dbinom(7, 10, .5)");
  near(B.binomialPmf(40, 100, 0.37), 0.06709430631, 1e-10, "dbinom(40, 100, .37)");
  near(B.binomialPmf(0, 5, 0), 1, 0, "p = 0");
});

test("betaPdf / betaCdf / betaQuantile against R", () => {
  near(B.betaPdf(0.75, 9.5, 4), 3.237503691, 1e-8, "dbeta(.75, 9.5, 4)");
  near(B.betaCdf(0.6, 9.5, 4), 0.1952786423, 1e-9, "pbeta(.6, 9.5, 4)");
  near(B.betaCdf(0.3, 0.5, 0.5), 0.3690101196, 1e-9, "pbeta(.3, .5, .5)");
  near(B.betaQuantile(0.025, 9.5, 4), 0.4454859425, 1e-9, "qbeta(.025, 9.5, 4)");
  near(B.betaQuantile(0.975, 9.5, 4), 0.9051000792, 1e-9, "qbeta(.975, 9.5, 4)");
  near(B.betaQuantile(0.5, 2.5, 1), 0.7578582833, 1e-9, "qbeta(.5, 2.5, 1)");
});

test("logGamma(4.5) against R lgamma", () => {
  near(B.logGamma(4.5), 2.453736571, 1e-9);
});

// --- Normal, logistic, normal-normal ---------------------------------------

test("normalPdf / normalCdf / normalQuantile against R", () => {
  near(B.normalPdf(1.3, 0.4, 0.7), 0.2493758204, 1e-10, "dnorm(1.3, .4, .7)");
  near(B.normalCdf(1.3, 0.4, 0.7), 0.9007286032, 2e-7, "pnorm(1.3, .4, .7)");
  near(B.normalCdf(-3), 0.001349898032, 2e-9, "pnorm(-3)");
  near(B.normalQuantile(0.975), 1.959963985, 1e-8, "qnorm(.975)");
  near(B.normalQuantile(0.001), -3.090232306, 1e-8, "qnorm(.001)");
});

test("plogis / qlogis", () => {
  near(B.plogis(0.8), 0.6899744811, 1e-10, "plogis(.8)");
  near(B.qlogis(B.plogis(-1.7)), -1.7, 1e-12, "round-trip");
});

test("Normal-normal: prior N(0, 1), xbar .5, se .2 (cross-checked with R dnorm)", () => {
  const post = B.normalNormalPosterior(0, 1, 0.5, 0.2);
  near(post.mean, 0.4807692308, 1e-10, "posterior mean");
  near(post.sd, 0.1961161351, 1e-10, "posterior sd");
  // R: dnorm(0, pm, psd) / dnorm(0, 0, 1) = 0.2526476564, identical to the
  // marginal-likelihood ratio dnorm(.5, 0, .2) / dnorm(.5, 0, sqrt(1 + .04)).
  near(B.savageDickeyBF01(0, 1, 0.5, 0.2), 0.2526476564, 1e-10, "Savage–Dickey BF01");
});

test("Exact LOO elpd, known sigma (R reference by numerical integration)", () => {
  const y = [0.3, -0.2, 0.8, 0.5, 1.1, 0.1];
  const m1 = B.elpdNormalKnownSigma(y, 1, 0, 1);
  near(m1.elpd, -6.63894038157, 1e-9, "elpd M1");
  near(m1.se, 0.294669306172, 1e-9, "se M1");
  // R: sum(dnorm(y, 0, 1, log = TRUE)) = -6.63363119923
  near(B.elpdNormalKnownSigma(y, 1, 0, 0).elpd, -6.63363119923, 1e-9, "elpd M0 (mu fixed)");
});

// --- Samplers ---------------------------------------------------------------

test("RNG is reproducible for a fixed seed", () => {
  const a = B.makeRng(42), b = B.makeRng(42);
  for (let i = 0; i < 100; i++) assert.equal(a.normal(), b.normal());
});

test("Metropolis on N(0, 1): mean 0 and SD 1 within tolerance over 20,000 steps (seed 2026)", () => {
  const rng = B.makeRng(2026);
  const logp = ([x]) => -0.5 * x * x;
  let x = [0];
  const draws = [], acc = [];
  for (let i = 0; i < 20000; i++) {
    const s = B.metropolisStep(x, logp, 2.4, rng);
    x = s.x; draws.push(x[0]); acc.push(s.accepted);
  }
  const m = draws.reduce((s, v) => s + v, 0) / draws.length;
  const sd = Math.sqrt(draws.reduce((s, v) => s + (v - m) ** 2, 0) / (draws.length - 1));
  const r1 = B.lag1Autocorr(draws);
  const ess = B.essAR1(draws.length, r1);
  // Monte Carlo SE of the mean is ~ 1/sqrt(ESS); allow 4 MCSE.
  near(m, 0, 4 / Math.sqrt(ess), "mean");
  near(sd, 1, 0.05, "sd");
  const ar = B.acceptanceRate(acc);
  assert.ok(ar > 0.35 && ar < 0.55, `acceptance rate ${ar} outside .35–.55`);
  console.log(`      mean ${m.toFixed(4)}, sd ${sd.toFixed(4)}, acceptance ${ar.toFixed(3)}, lag-1 r ${r1.toFixed(3)}, ESS(AR1) ${ess.toFixed(0)}`);
});

test("Leapfrog is reversible and nearly conserves energy", () => {
  const { logp, grad } = B.corrNormal2D(0.8);
  const x0 = [0.5, -1.0], p0 = [1.2, 0.3];
  const fwd = B.leapfrog(x0, p0, grad, 0.1, 25);
  const back = B.leapfrog(fwd.x, fwd.p.map((v) => -v), grad, 0.1, 25);
  near(back.x[0], x0[0], 1e-10, "x[0] back");
  near(back.x[1], x0[1], 1e-10, "x[1] back");
  const H = (x, p) => -logp(x) + 0.5 * (p[0] ** 2 + p[1] ** 2);
  near(H(fwd.x, fwd.p), H(x0, p0), 0.05, "energy");
  assert.equal(fwd.path.length, 26);
});

test("HMC on corrNormal2D(.9): marginal SDs near 1, correlation near .9 (seed 7)", () => {
  const rng = B.makeRng(7);
  const { logp, grad } = B.corrNormal2D(0.9);
  let x = [0, 0];
  const a = [], b = [];
  for (let i = 0; i < 4000; i++) {
    x = B.hmcStep(x, logp, grad, 0.15, 15, rng).x;
    a.push(x[0]); b.push(x[1]);
  }
  const mean = (v) => v.reduce((s, z) => s + z, 0) / v.length;
  const ma = mean(a), mb = mean(b);
  const sa = Math.sqrt(mean(a.map((v) => (v - ma) ** 2)));
  const sb = Math.sqrt(mean(b.map((v) => (v - mb) ** 2)));
  const r = mean(a.map((v, i) => (v - ma) * (b[i] - mb))) / (sa * sb);
  near(sa, 1, 0.08, "sd a"); near(sb, 1, 0.08, "sd b"); near(r, 0.9, 0.03, "rho");
});

test("lag1Autocorr of an alternating series is near -1; essAR1(n, 0) = n", () => {
  const alt = Array.from({ length: 1000 }, (_, i) => (i % 2 ? 1 : -1));
  near(B.lag1Autocorr(alt), -1, 0.01);
  assert.equal(B.essAR1(500, 0), 500);
});

console.log(`\n${passed} passed, ${failures.length} failed`);
if (failures.length) process.exit(1);
