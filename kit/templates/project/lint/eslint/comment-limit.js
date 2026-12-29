const LICENSE_PATTERN = /@license|@preserve|^[!*\s]*copyright\b|spdx-license-identifier/i
const PRETTIER_IGNORE_PATTERN = /^\s*prettier-ignore\b/
const URL_PATTERN = /https?:\/\/\S+/
const SUPPRESSION_PATTERN = /^\s*(eslint-disable|@ts-ignore|@ts-expect-error|@ts-nocheck)/
const FORBIDDEN = 'forbidden'
const RULE_TYPE = 'suggestion'
const DOC_COMMENT_MARK = '*'
const DESCRIPTION =
  'Allow only license headers, prettier-ignore, links to issues or specs, and doc comments on exported declarations.'
const MESSAGE =
  'Delete this comment. Rename, extract or type the code so it needs no prose. Allowed: license headers, prettier-ignore, issue or spec links, doc comments on exports.'
const CommentType = Object.freeze({ BLOCK: 'Block', SHEBANG: 'Shebang' })
const DECLARATION_TYPES = new Set([
  'ExportNamedDeclaration',
  'ExportDefaultDeclaration',
  'TSInterfaceDeclaration',
  'TSTypeAliasDeclaration',
])

function isApiDocComment(comment, sourceCode) {
  if (comment.type !== CommentType.BLOCK || !comment.value.startsWith(DOC_COMMENT_MARK)) return false
  const next = sourceCode.getTokenAfter(comment, { includeComments: false })
  if (!next) return false
  const node = sourceCode.getNodeByRangeIndex(next.range[0])
  let current = node
  while (current) {
    if (DECLARATION_TYPES.has(current.type) && current.range[0] === next.range[0]) return true
    current = current.parent
  }
  return false
}

function isAllowed(comment, sourceCode) {
  if (SUPPRESSION_PATTERN.test(comment.value)) return false
  if (LICENSE_PATTERN.test(comment.value)) return true
  if (PRETTIER_IGNORE_PATTERN.test(comment.value)) return true
  if (URL_PATTERN.test(comment.value)) return true
  return isApiDocComment(comment, sourceCode)
}

export default {
  meta: {
    type: RULE_TYPE,
    docs: {
      description: DESCRIPTION,
    },
    schema: [],
    messages: {
      [FORBIDDEN]: MESSAGE,
    },
  },
  create(context) {
    const sourceCode = context.sourceCode
    return {
      Program() {
        for (const comment of sourceCode.getAllComments()) {
          if (comment.type === CommentType.SHEBANG) continue
          if (!isAllowed(comment, sourceCode)) {
            context.report({ loc: comment.loc, messageId: FORBIDDEN })
          }
        }
      },
    }
  },
}
