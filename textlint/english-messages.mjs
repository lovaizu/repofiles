// The shapes are those of the messages of version 1.7.2 of
// @textlint-ja/textlint-rule-preset-ai-writing, which textlint/package.json
// pins.

const mechanical = (subject) => new RegExp(`^${subject}は機械的な印象を与える可能性があります。より自然な表現を検討してください。$`, "u");
const mechanicalEnd = "can seem mechanical. Consider a more natural phrasing.";

const separators = { コロン: "colon", ハイフン: "hyphen", ダッシュ: "dash" };

const shapes = [
  [
    mechanical(String.raw`リストアイテムで強調（\*\*）と(コロン|ハイフン|ダッシュ)（(.+)）の組み合わせ`),
    (name, separator) => `The combination of bold (**) and a ${separators[name]} (${separator}) in a list item ${mechanicalEnd}`,
  ],
  [
    /^リストアイテムでの絵文字「(.+)」の使用は、読み手によっては機械的な印象を与える場合があります。テキストベースの表現も検討してみてください。$/u,
    (emoji) => `The emoji "${emoji}" in a list item can seem mechanical to some readers. Consider writing it as text too.`,
  ],
  [mechanical("絵文字と太字の組み合わせ"), () => `The combination of an emoji and bold text ${mechanicalEnd}`],
  [
    mechanical("リストアイテムで絵文字と太字の組み合わせ"),
    () => `The combination of an emoji and bold text in a list item ${mechanicalEnd}`,
  ],
  [
    mechanical(String.raw`「\*\*(.+)\*\*」のような太字の情報プレフィックス`),
    (prefix) => `A bold info prefix such as "**${prefix}**" ${mechanicalEnd}`,
  ],
  [
    mechanical(String.raw`リストアイテムで「\*\*(.+)\*\*」のような太字の情報プレフィックス`),
    (prefix) => `A bold info prefix such as "**${prefix}**" in a list item ${mechanicalEnd}`,
  ],
  [
    /^見出し内の太字は不要です。見出し自体が強調のため、追加の太字は冗長です。$/u,
    () => "Bold text in a heading isn't needed. A heading is already emphasis, so bold text in it is redundant.",
  ],
];

export function englishMessage(message) {
  for (const [shape, english] of shapes) {
    const match = message.match(shape);
    if (match) return english(...match.slice(1));
  }
  return message;
}
