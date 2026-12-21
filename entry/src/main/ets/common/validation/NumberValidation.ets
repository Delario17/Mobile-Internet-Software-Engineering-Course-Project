export class NumberValidation {
  static isSafeInteger(value: number): boolean {
    return Number.isFinite(value) && Math.floor(value) === value &&
      Math.abs(value) <= Number.MAX_SAFE_INTEGER;
  }

  static isNonNegativeSafeInteger(value: number): boolean {
    return NumberValidation.isSafeInteger(value) && value >= 0;
  }

  static isFiniteInRange(value: number, minimum: number, maximum: number): boolean {
    return Number.isFinite(value) && value >= minimum && value <= maximum;
  }
}
