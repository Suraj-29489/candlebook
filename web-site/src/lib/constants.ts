import { PaperTheme } from '@/types/journal';

export const APP_CONSTANTS = {
  productName: 'Candlebook',
  journalPageTitle: 'Trading Journal',
  appVersion: '1.0.0',
  tagline: 'Quiet pages for deliberate reflection',
  desktopBreakpoint: 920,
  tabletBreakpoint: 640,
  ruledLineHeight: 32,
  marginLineOffset: 44,
  defaultPaperWidth: 780,
  guestUserId: 'local-guest',
  optionalSectionPresets: [
    'Market Context',
    'Execution Notes',
    'Emotional Check-in',
    'Key Takeaways',
    'Risk Management',
    'Chart Observations',
    'Tomorrow Focus',
  ],
  reflectionMoods: [
    'Calm',
    'Focused',
    'Disciplined',
    'Hesitant',
    'Impatient',
    'Reflective',
  ],
  tagColorHexes: [
    '#704628',
    '#8B5E3C',
    '#5D6F4B',
    '#A64B3A',
    '#5C6F82',
    '#8A6A3E',
    '#6D5873',
  ],
  highlightSwatches: [
    { label: 'Amber Wash', hex: '#F6DF9F' },
    { label: 'Warm Apricot', hex: '#F7CFB5' },
    { label: 'Sage Whisper', hex: '#DCE5CE' },
    { label: 'Sky Slate', hex: '#D8E3EC' },
    { label: 'Rose Chalk', hex: '#EED6D3' },
  ],
} as const;

export const APP_COLORS = {
  warmCream: '#F4E9D9',
  deepBrown: '#704628',
  paperBeige: '#E9D6BD',
  notebookWhite: '#FFF9F0',
  textBrown: '#68472E',
  darkEspresso: '#432815',
  mutedInk: '#8C6B51',
  faintInk: '#B3987E',
  subtleBorder: '#D6BE9F',
  warmDivider: '#E1CCB0',
  ruledLine: '#E6D5BE',
  marginRule: '#D99B93',
  cardHover: '#F0E1CC',
  selectedTint: '#E2CAAB',
  badgeNeutral: '#8B5E3C',
  sageInk: '#5D6F4B',
  terracottaAlert: '#A64B3A',
  amberSync: '#B57C36',
} as const;

export const PAPER_THEME_CONFIG: Record<
  PaperTheme,
  { label: string; description: string; background: string; card: string; ruled: string }
> = {
  warmCream: {
    label: 'Warm Cream',
    description: 'Signature sun-warmed cream paper',
    background: '#F4E9D9',
    card: '#FFF9F0',
    ruled: '#E6D5BE',
  },
  crispIvory: {
    label: 'Crisp Ivory',
    description: 'Lighter ivory sheet for daylight reading',
    background: '#F6F2EA',
    card: '#FFFCF7',
    ruled: '#E7DFD3',
  },
  agedParchment: {
    label: 'Aged Parchment',
    description: 'Deeper vintage study parchment',
    background: '#EAD8BF',
    card: '#FAF0DF',
    ruled: '#DFCAAE',
  },
};

export const SYNCABLE_SETTING_KEYS = new Set<string>([
  'default_margin_line',
  'theme_paper_tone',
  'writing_font_size',
  'writing_font_family',
  'auto_save_enabled',
  'gdrive_connected_email',
  'gdrive_connected_name',
  'gdrive_auto_backup',
  'gdrive_last_backup_at',
  'gdrive_last_status',
  'gdrive_backup_history',
]);
