import js from "@eslint/js";
import tsPlugin from "@typescript-eslint/eslint-plugin";
import importPlugin from "eslint-plugin-import";
import globals from "globals";

export default [
  {
    ignores: [
      "lib/**/*", // Ignore built files.
    ],
  },
  js.configs.recommended,
  ...tsPlugin.configs["flat/recommended"],
  {
    files: ["**/*.js", "**/*.mjs", "**/*.ts"],
    languageOptions: {
      globals: globals.node,
      parserOptions: {
        project: ["tsconfig.json", "tsconfig.dev.json"],
      },
    },
    plugins: { import: importPlugin },
    rules: {
      quotes: ["error", "double"],
      "import/no-unresolved": 0,
      indent: ["error", 2],
      // eslint 9 と typescript-eslint 8 の recommended が外した・緩めた規則を、eslint 8 と typescript-eslint 6 の recommended と同じ強さで有効にする
      "no-class-assign": "error",
      "no-constant-condition": ["error", { checkLoops: "all" }],
      "no-extra-semi": "error",
      "no-inner-declarations": ["error", "functions", { blockScopedFunctions: "disallow" }],
      "no-mixed-spaces-and-tabs": "error",
      "no-with": "error",
      // typescript-eslint 8 の recommended は、firebase-functions の読み込みに使う import = require も弾く no-require-imports に置き換えた
      "@typescript-eslint/no-require-imports": "off",
      "@typescript-eslint/no-var-requires": "error",
      // 版上げで recommended に増えた規則は、移行の前に無かったため有効にしない (https://github.com/bannzai/medicalarm/issues/712 )
      "no-constant-binary-expression": "off",
      "no-empty-static-block": "off",
      "no-unused-private-class-members": "off",
      "@typescript-eslint/no-unused-expressions": "off",
      "@typescript-eslint/prefer-namespace-keyword": "off",
    },
  },
];
