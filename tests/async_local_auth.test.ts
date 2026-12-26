import { afterEach, describe, expect, it } from 'vitest';
import {
  getAuthRateLimitSecret,
  hashLocalPassword,
  hashLocalPasswordAsync,
  verifyLocalPassword,
  verifyLocalPasswordAsync,
} from '../src/server/modules/auth/local-auth.ts';

const previousAuthSecret = process.env.AUTH_RATE_LIMIT_SECRET;
const previousSessionSecret = process.env.LOCAL_SESSION_SECRET;

afterEach(() => {
  if (previousAuthSecret === undefined) delete process.env.AUTH_RATE_LIMIT_SECRET;
  else process.env.AUTH_RATE_LIMIT_SECRET = previousAuthSecret;
  if (previousSessionSecret === undefined) delete process.env.LOCAL_SESSION_SECRET;
  else process.env.LOCAL_SESSION_SECRET = previousSessionSecret;
});

describe('local password async operations', () => {
  it('verifies hashes produced by both the synchronous and asynchronous APIs', async () => {
    const syncHash = hashLocalPassword('SecurePassword2026');
    const asyncHash = await hashLocalPasswordAsync('AnotherSecure2026');

    await expect(verifyLocalPasswordAsync('SecurePassword2026', syncHash)).resolves.toBe(true);
    await expect(verifyLocalPasswordAsync('wrong-password', syncHash)).resolves.toBe(false);
    expect(verifyLocalPassword('AnotherSecure2026', asyncHash)).toBe(true);
    await expect(verifyLocalPasswordAsync('AnotherSecure2026', asyncHash)).resolves.toBe(true);
    await expect(verifyLocalPasswordAsync('bad', 'not-a-scrypt-hash')).resolves.toBe(false);
  });

  it('lets the event loop run while a password verification is in progress', async () => {
    const hash = hashLocalPassword('EventLoopPassword2026');
    let timerRan = false;
    const timer = new Promise<void>((resolve) => {
      setImmediate(() => {
        timerRan = true;
        resolve();
      });
    });
    const verification = verifyLocalPasswordAsync('EventLoopPassword2026', hash);

    await Promise.all([timer, verification]);
    expect(timerRan).toBe(true);
    await expect(verification).resolves.toBe(true);
  });
});

describe('auth rate-limit secret configuration', () => {
  it('accepts an explicitly configured, sufficiently long secret', () => {
    delete process.env.LOCAL_SESSION_SECRET;
    process.env.AUTH_RATE_LIMIT_SECRET = 'a'.repeat(48);
    expect(getAuthRateLimitSecret()).toEqual(Buffer.from('a'.repeat(48), 'utf8'));
  });

  it('rejects short or reused secrets instead of falling back to a public constant', () => {
    delete process.env.LOCAL_SESSION_SECRET;
    process.env.AUTH_RATE_LIMIT_SECRET = 'too-short';
    expect(() => getAuthRateLimitSecret()).toThrow(/au moins 32 caractères/);

    process.env.AUTH_RATE_LIMIT_SECRET = 'same-secret'.repeat(4);
    process.env.LOCAL_SESSION_SECRET = 'same-secret'.repeat(4);
    expect(() => getAuthRateLimitSecret()).toThrow(/AUTH_RATE_LIMIT_SECRET doit être strictement différent/);
  });
});
