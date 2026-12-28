// Verifica se classes e triggers seguem o padrão de camadas descrito no CLAUDE.md.
// Uso: node scripts/check-apex-architecture.js [pasta]
const fs = require("fs");
const path = require("path");

const root = process.argv[2] || "force-app";
const files = fs
  .readdirSync(root, { recursive: true })
  .map((file) => path.join(root, file));
const errors = [];

// Remove comentários e strings para não casar com texto que não é código.
const readCode = (file) =>
  fs
    .readFileSync(file, "utf8")
    .replace(/'(?:\\.|[^'\\])*'|\/\*[\s\S]*?\*\/|\/\/.*/g, (match) =>
      match.startsWith("'") ? "''" : " "
    );

const triggersByObject = new Map();

for (const file of files.filter((name) => name.endsWith(".cls"))) {
  const name = path.basename(file, ".cls");
  const code = readCode(file);
  const declaration = code.split("{")[0];
  const isInterface = /\binterface\s+\w+/i.test(declaration);
  const implemented = (
    declaration.match(/\bimplements\s+([\s\S]+)/i)?.[1] ?? ""
  )
    .split(",")
    .map((item) => item.trim().toLowerCase());
  const requireInterface = (expected) => {
    if (!implemented.includes(expected.toLowerCase())) {
      errors.push(`${file}: ${name} deve implementar ${expected}`);
    }
  };

  if (isInterface || /@IsTest\b/i.test(declaration)) {
    continue;
  }
  if (name.endsWith("Service")) {
    requireInterface(`I${name}`);
  } else if (name.endsWith("Selector")) {
    requireInterface("ISelector");
  } else if (
    name.endsWith("TriggerHandler") &&
    name !== "TriggerHandler" &&
    !/\bextends\s+TriggerHandler\b/i.test(declaration)
  ) {
    errors.push(`${file}: ${name} deve estender TriggerHandler`);
  }
  if (!name.endsWith("Selector") && /\[\s*SELECT\b/i.test(code)) {
    errors.push(`${file}: mova a consulta SOQL para um selector`);
  }
}

for (const file of files.filter((name) => name.endsWith(".trigger"))) {
  const code = readCode(file);
  const match = code.match(
    /^\s*trigger\s+\w+\s+on\s+(\w+)\s*\([^)]*\)\s*\{([\s\S]*)\}\s*$/i
  );
  if (!match) {
    errors.push(`${file}: declaração de trigger não reconhecida`);
    continue;
  }
  const [, objectName, body] = match;
  if (
    !/^\s*new\s+\w+TriggerHandler\s*\(\s*\)\s*\.\s*run\s*\(\s*\)\s*;\s*$/i.test(
      body
    )
  ) {
    errors.push(
      `${file}: o corpo deve conter só "new <Objeto>TriggerHandler().run();"`
    );
  }
  const key = objectName.toLowerCase();
  if (triggersByObject.has(key)) {
    errors.push(
      `${file}: ${objectName} já tem o trigger ${triggersByObject.get(key)}`
    );
  }
  triggersByObject.set(key, file);
}

if (errors.length > 0) {
  console.error(errors.join("\n"));
  process.exit(1);
}
console.log("Arquitetura Apex: OK");
