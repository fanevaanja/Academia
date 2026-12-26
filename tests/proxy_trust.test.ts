import { afterEach, describe, expect, it } from 'vitest';
import { resolveTrustProxy } from '../src/server/app.ts';

const previousTrustProxy = process.env.TRUST_PROXY;

afterEach(() => {
  if (previousTrustProxy === undefined) delete process.env.TRUST_PROXY;
  else process.env.TRUST_PROXY = previousTrustProxy;
});

describe('reverse proxy trust configuration', () => {
  it('keeps proxy trust disabled by default', () => {
    delete process.env.TRUST_PROXY;
    expect(resolveTrustProxy()).toBe(false);
  });

  it('rejects trust-all configuration and hop counts above the bound', () => {
    process.env.TRUST_PROXY = 'true';
    expect(() => resolveTrustProxy()).toThrow(/TRUST_PROXY=true est interdit/);
    process.env.TRUST_PROXY = '6';
    expect(() => resolveTrustProxy()).toThrow(/compris entre 1 et 5/);
  });

  it('accepts a bounded hop count or an explicit trusted address/CIDR list', () => {
    process.env.TRUST_PROXY = '2';
    expect(resolveTrustProxy()).toBe(2);
    process.env.TRUST_PROXY = '127.0.0.1, 10.20.0.0/16';
    expect(resolveTrustProxy()).toBe('127.0.0.1,10.20.0.0/16');
  });
});
