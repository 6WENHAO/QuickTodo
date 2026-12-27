/**
 * Visual palette aligned with the macOS client (Preferences.swift):
 * light surface #F3F7F6 / card #FFFFFF / ink #112529 / muted #52646A,
 * dark surface #182124 / card #253135 / ink #F7FAFA / muted #BCCACC,
 * four accent choices (teal / blue / purple / orange) with light & dark pairs.
 */
export interface QtPalette {
  dark: boolean;
  accent: number;
  brand: string;
  brandSoft: string;
  matBrand: string;
  onBrand: string;
  lowPriority: string;
}

export const QT_THEME_NAMES: string[] = ['跟随系统', '浅色', '深色'];
export const QT_ACCENT_NAMES: string[] = ['青绿', '蓝色', '紫色', '橙色'];

const ACCENT_LIGHT: string[] = ['#007469', '#225DBD', '#6946BC', '#AD490F'];
const ACCENT_DARK: string[] = ['#64E1C7', '#92BFFF', '#C7ACFF', '#FFAC72'];
const ACCENT_MAT_LIGHT: string[] = ['#99007469', '#99225DBD', '#996946BC', '#99AD490F'];
const ACCENT_MAT_DARK: string[] = ['#9964E1C7', '#9992BFFF', '#99C7ACFF', '#99FFAC72'];

export function qtAccentColor(dark: boolean, accent: number): string {
  const idx: number = Math.max(0, Math.min(3, Math.floor(accent)));
  return dark ? ACCENT_DARK[idx] : ACCENT_LIGHT[idx];
}

export function qtTheme(dark: boolean, accent: number): QtPalette {
  const idx: number = Math.max(0, Math.min(3, Math.floor(accent)));
  const brand: string = dark ? ACCENT_DARK[idx] : ACCENT_LIGHT[idx];
  const matBrand: string = dark ? ACCENT_MAT_DARK[idx] : ACCENT_MAT_LIGHT[idx];
  return {
    dark: dark,
    accent: idx,
    brand: brand,
    // 12% tint of the accent over card/surface, same role as macOS tint.withAlphaComponent(0.08...0.2).
    brandSoft: '#20' + brand.slice(1),
    matBrand: matBrand,
    // macOS accent light colors are dark (use white text); dark colors are pastel (use dark text).
    onBrand: dark ? '#10201F' : '#FFFFFF',
    lowPriority: dark ? '#0A84FF' : '#007AFF'
  };
}
