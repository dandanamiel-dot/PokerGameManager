// Same money formatting as Theme/MoneyFormat.swift: "₪150", "-₪50", "+₪50".

function number(value: number): string {
  const abs = Math.abs(value)
  const hasCents = Math.abs(Math.round(abs) - abs) >= 0.005
  return abs.toLocaleString('en-US', {
    minimumFractionDigits: hasCents ? 2 : 0,
    maximumFractionDigits: hasCents ? 2 : 0,
  })
}

export function money(value: number, symbol: string): string {
  return (value < 0 ? '-' : '') + symbol + number(value)
}

export function signedMoney(value: number, symbol: string): string {
  if (Math.abs(value) < 0.005) return symbol + '0'
  return (value > 0 ? '+' : '-') + symbol + number(value)
}

export function pluralize(count: number, singular: string, plural?: string): string {
  return `${count} ${count === 1 ? singular : plural ?? singular + 's'}`
}

/** Parses what someone typed as an amount ("1,200", "50.5"). */
export function parseAmount(text: string): number | null {
  const n = Number(text.replace(/[,\s]/g, ''))
  return Number.isFinite(n) && text.trim() !== '' ? n : null
}
