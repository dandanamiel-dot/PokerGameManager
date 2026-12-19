// Port of LiveCore/JoinCode.swift: one Join box that takes a group code
// (6 letters/digits, permanent membership) or a game code (6 digits, one live
// game), bare, inside an invite message, or as an invite link.

export type JoinCode = { kind: 'group' | 'game'; code: string }

const LENGTH = 6
const GROUP_ALPHABET = new Set('ABCDEFGHJKLMNPQRSTUVWXYZ23456789')
const isDigit = (c: string) => c >= '0' && c <= '9'
const isAlnum = (c: string) => /^[A-Za-z0-9]$/.test(c)
const all = (s: string, f: (c: string) => boolean) => [...s].every(f)

export function classify(code: string): JoinCode | null {
  if (code.length !== LENGTH) return null
  if (all(code, isDigit)) return { kind: 'game', code }
  if (all(code, (c) => GROUP_ALPHABET.has(c))) return { kind: 'group', code }
  return null
}

function codeInLink(link: string): JoinCode | null {
  let url: URL
  try {
    url = new URL(link)
  } catch {
    return null
  }
  for (const [name, value] of url.searchParams) {
    if (name.toLowerCase() === 'c' || name.toLowerCase() === 'code') {
      const code = classify([...value].filter(isAlnum).join('').toUpperCase())
      if (code) return code
      break
    }
  }
  // Custom schemes (allinpoker://join/CODE) put "join" in the host
  const parts = (url.host + url.pathname).split('/').filter(Boolean)
  const last = parts[parts.length - 1]
  if (last) {
    const code = classify([...decodeURIComponent(last)].filter(isAlnum).join('').toUpperCase())
    if (code) return code
  }
  return null
}

const tokenize = (text: string) => text.split(/[^A-Za-z0-9]+/).filter(Boolean)

function candidates(tokens: string[], requireCodeLikeGroup: boolean): JoinCode[] {
  const found: JoinCode[] = []
  tokens.forEach((token, index) => {
    if (all(token, isDigit)) {
      let digits = ''
      let next = index
      while (next < tokens.length && all(tokens[next], isDigit) && digits.length < LENGTH) {
        digits += tokens[next]
        next++
      }
      if (digits.length === LENGTH) found.push({ kind: 'game', code: digits })
      return
    }
    const code = classify(token.toUpperCase())
    if (!code) return
    if (requireCodeLikeGroup) {
      const hasDigit = [...token].some(isDigit)
      const capitalized = token === token.toUpperCase()
      if (!hasDigit && !capitalized) return
    }
    found.push(code)
  })
  return found
}

export function parseJoinCode(text: string): JoinCode | null {
  const trimmed = text.trim()
  if (!trimmed) return null

  // 1. Just the code, maybe with spaces or dashes
  const compact = trimmed.replace(/[\s-]/g, '').toUpperCase()
  const bare = classify(compact)
  if (bare) return bare

  // 2. A link anywhere in the text
  for (const word of trimmed.split(/\s+/)) {
    if (word.includes('://')) {
      const code = codeInLink(word)
      if (code) return code
    }
  }

  // 3. An invite message: the code follows the last "code" label
  const at = trimmed.toLowerCase().lastIndexOf('code')
  if (at >= 0) {
    const code = candidates(tokenize(trimmed.slice(at + 4)), false)[0]
    if (code) return code
  }

  // 4. Any code-looking word, preferring the last one
  const words = candidates(tokenize(trimmed), true)
  if (words.length) return words[words.length - 1]

  // 5. Digits scattered through the text
  const digits = [...trimmed].filter(isDigit).join('')
  if (digits.length === LENGTH) return { kind: 'game', code: digits }
  return null
}
