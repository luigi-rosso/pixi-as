import { Dict } from '../lib/pixi';
import { i18nDict } from './i18n-en';

export type I18nKey = string;

export class I18n {
    public readonly dict: Dict<string> = i18nDict;

    public t(k: string): string {
        return this.dict[k];
    }
}

export const i18n = new I18n();
