import { jsonrepair } from './src/main/ets/vendor/regular/jsonrepair';
import { JSONRepairError } from './src/main/ets/vendor/utils/JSONRepairError';

export { JSONRepairError };

export function repairJson(text: string): string {
  return jsonrepair(text) as string;
}