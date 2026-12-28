// @ts-nocheck
// Ported from jsonrepair 3.15.0 (ISC License, Copyright (c) 2020-2026 by Jos de Jong). See THIRD_PARTY_NOTICES.md.
export class JSONRepairError extends Error {
  constructor(message, position) {
    super(`${message} at position ${position}`);
    this.position = position;
  }
}

