// Runs tests/database/queries.lua against a real MariaDB or MySQL. The database must be empty.
// WARDLOCK_TEST_DB=mysql://user:password@host:port/database node tests/database/run.mjs
import { spawn } from "node:child_process";
import path from "node:path";
import readline from "node:readline";
import { fileURLToPath } from "node:url";
import { createConnection } from "mysql2/promise";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");

function stop(message) {
  console.error(message);
  process.exit(1);
}

// The only tables that are ever dropped, and only after the database was seen to be empty.
const TABLES = [
  "wardlock_lists", "wardlock_garments", "wardlock_pauses", "wardlock_corrections", "wardlock_kept_garments",
  "wardlock_backups", "wardlock_fingerprints", "playerskins", "player_outfits", "management_outfits", "users", "starter_outfits",
];
const DROP = `DROP TABLE IF EXISTS ${TABLES.map((name) => `\`${name}\``).join(", ")}`;

// The tables of qb-clothing 1.2.0, with the columns, keys and charsets of its SQL file.
const QB_CLOTHING = 1; // QbClothing.VERSION
const QB_TABLES = [
  "CREATE TABLE `playerskins` (`id` int(11) NOT NULL AUTO_INCREMENT, `citizenid` varchar(255) NOT NULL, "
    + "`model` varchar(255) NOT NULL, `skin` text NOT NULL, `active` tinyint(2) NOT NULL DEFAULT 1, "
    + "PRIMARY KEY (`id`), KEY `citizenid` (`citizenid`), KEY `active` (`active`)) ENGINE=InnoDB DEFAULT CHARSET=latin1",
  "CREATE TABLE `player_outfits` (`id` int(11) NOT NULL AUTO_INCREMENT, `citizenid` varchar(50) DEFAULT NULL, "
    + "`outfitname` varchar(50) NOT NULL, `model` varchar(50) DEFAULT NULL, `skin` text DEFAULT NULL, "
    + "`outfitId` varchar(50) NOT NULL, PRIMARY KEY (`id`), KEY `citizenid` (`citizenid`), "
    + "KEY `outfitId` (`outfitId`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
];

// The tables of illenium-appearance, with the columns, keys and charsets of its SQL files (5.7.0 and 6.0.1).
function schema(version) {
  if (version === QB_CLOTHING) return QB_TABLES;
  const six = version === 6;
  const id = "`id` int(11) NOT NULL AUTO_INCREMENT";
  const name = (column) => `\`${column}\` varchar(50) NOT NULL`;
  const clothes = `\`props\` ${six ? "text" : "varchar(1000)"} DEFAULT NULL, `
    + `\`components\` ${six ? "text" : "varchar(1500)"} DEFAULT NULL`;
  const tables = {
    playerskins: [`${id}, \`citizenid\` varchar(255) NOT NULL, \`model\` varchar(255) NOT NULL, `
      + "`skin` text NOT NULL, `active` tinyint(4) NOT NULL DEFAULT 1, PRIMARY KEY (`id`), "
      + "KEY `citizenid` (`citizenid`), KEY `active` (`active`)", "latin1"],
    player_outfits: [`${id}, \`citizenid\` varchar(50) DEFAULT NULL, \`outfitname\` varchar(50) NOT NULL DEFAULT '0', `
      + `\`model\` varchar(50) DEFAULT NULL, ${clothes}, `
      + (six ? "`hair` varchar(255) DEFAULT NULL, `headoverlays` varchar(1000) DEFAULT NULL, " : "")
      + "PRIMARY KEY (`id`), UNIQUE KEY `citizenid_outfitname_model` (`citizenid`, `outfitname`, `model`), "
      + "KEY `citizenid` (`citizenid`)", "utf8mb4"],
    management_outfits: [`${id}, ${name("job_name")}, ${name("type")}, \`minrank\` int(11) NOT NULL DEFAULT 0, `
      + (six ? "`maxrank` int(11) DEFAULT NULL, " : "")
      + `${name("name")} DEFAULT 'Cool Outfit', ${name("gender")} DEFAULT 'male', \`model\` varchar(50) DEFAULT NULL, `
      + `${clothes}, PRIMARY KEY (\`id\`)`, "utf8mb4"],
    users: ["`identifier` varchar(60) NOT NULL, `skin` longtext DEFAULT NULL, PRIMARY KEY (`identifier`)", "utf8mb4"],
  };
  if (six) {
    tables.starter_outfits = [`${id}, ${name("name")}, \`gender\` varchar(10) NOT NULL, ${name("model")}, `
      + "`props` text NOT NULL, `components` text NOT NULL, PRIMARY KEY (`id`), KEY `model` (`model`)", "utf8mb4"];
  }
  return Object.entries(tables).map(([table, [columns, charset]]) =>
    `CREATE TABLE \`${table}\` (${columns}) ENGINE=InnoDB DEFAULT CHARSET=${charset}`);
}

// The typeCast of oxmysql, which changes what the queries return.
function typeCast(field, next) {
  switch (field.type) {
    case "DATETIME": case "DATETIME2": case "TIMESTAMP": case "TIMESTAMP2": case "NEWDATE": {
      const value = field.string();
      return value ? new Date(value).getTime() : null;
    }
    case "DATE": {
      const value = field.string();
      return value ? new Date(value + " 00:00:00").getTime() : null;
    }
    case "TINY": {
      if (field.length !== 1) return next();
      const value = field.string();
      return value === null ? null : value === "1";
    }
    case "BIT": {
      const buffer = field.buffer();
      if (!buffer) return null;
      return buffer.length === 1 ? buffer[0] === 1 : buffer[0];
    }
    case "TINY_BLOB": case "MEDIUM_BLOB": case "LONG_BLOB": case "BLOB":
      if (field.charset === 63) {
        const value = field.buffer();
        return value === null ? [value] : [...value];
      }
      return field.string();
    default:
      return next();
  }
}

// The rule of oxmysql: missing values are NULL, and more values than `?` are an error.
function parseArguments(query, values = []) {
  const placeholders = query.match(/\?(?!\?)/g)?.length ?? 0;
  if (placeholders && values.length > placeholders) {
    throw new Error(`Expected ${placeholders} parameters, but received ${values.length}.`);
  }
  return [query, [...values, ...Array(Math.max(0, placeholders - values.length)).fill(null)]];
}

// A Lua literal. Bytes that are not printable ASCII are written as escapes of three digits.
function lua(value) {
  if (value === null || value === undefined) return "nil";
  if (typeof value === "boolean" || typeof value === "number") return String(value);
  if (typeof value === "string") {
    let out = "";
    for (const byte of Buffer.from(value, "utf8")) {
      const plain = byte >= 32 && byte <= 126 && byte !== 34 && byte !== 92;
      out += plain ? String.fromCharCode(byte) : "\\" + String(byte).padStart(3, "0");
    }
    return `"${out}"`;
  }
  if (Array.isArray(value)) return `{${value.map(lua).join(",")}}`;
  return `{${Object.entries(value).map(([key, item]) => `[${lua(key)}]=${lua(item)}`).join(",")}}`;
}

let connection;
let child;
let interrupted = false;

async function call({ kind, query, values, queries, version }) {
  if (kind === "query" || kind === "update") {
    const [result] = await connection.query(...parseArguments(query, values));
    return kind === "query" ? result : result.affectedRows;
  }
  // Like rawTransaction.ts of oxmysql: a failed query rolls back, and the answer is false.
  if (kind === "transaction") {
    const parsed = queries.map((item) => parseArguments(item.query, item.values));
    try {
      await connection.query("SET TRANSACTION ISOLATION LEVEL READ COMMITTED");
      await connection.beginTransaction();
      for (const item of parsed) await connection.query(...item);
      await connection.commit();
      return true;
    } catch (error) {
      await connection.rollback();
      console.error(`transaction rolled back: ${error.message.slice(0, 300)}`);
      return false;
    }
  }
  if (kind === "reset") {
    await connection.query(DROP);
    for (const statement of schema(version)) await connection.query(statement);
    return true;
  }
  throw new Error(`unknown call: ${kind}`);
}

// Returns the exit code of the Lua program, after answering all its calls one at a time.
async function serve() {
  child = spawn("lua5.4", ["tests/database/queries.lua"], { cwd: root, stdio: ["pipe", "pipe", "inherit"] });
  const exited = new Promise((resolve) => {
    child.on("error", (error) => {
      console.error(`lua5.4 could not start: ${error.message}`);
      resolve(1);
    });
    child.on("close", (code) => resolve(code ?? 1));
  });
  child.stdin.on("error", () => {}); // the program ended: its exit code says it
  try {
    for await (const line of readline.createInterface({ input: child.stdout })) {
      if (interrupted) break;
      const request = JSON.parse(line);
      let answer;
      try {
        answer = { value: await call(request) };
      } catch (error) {
        answer = { error: error.message };
      }
      child.stdin.write(`${lua(answer)}\n`);
    }
  } catch (error) {
    child.kill("SIGKILL");
    throw error;
  }
  return exited;
}

async function main() {
  const url = process.env.WARDLOCK_TEST_DB;
  if (!url) stop("Set WARDLOCK_TEST_DB to an empty database: mysql://user:password@host:port/database");
  let options;
  try {
    const parsed = new URL(url);
    if (parsed.protocol !== "mysql:") throw new Error("protocol");
    options = {
      host: parsed.hostname, port: Number(parsed.port || 3306), user: decodeURIComponent(parsed.username),
      password: decodeURIComponent(parsed.password), database: decodeURIComponent(parsed.pathname.slice(1)),
    };
  } catch {
    stop("WARDLOCK_TEST_DB is not a mysql:// URL");
  }
  if (!options.database) stop("WARDLOCK_TEST_DB has no database name");

  for (const signal of ["SIGINT", "SIGTERM", "SIGHUP"]) {
    process.on(signal, () => {
      interrupted = true;
      child?.kill("SIGKILL");
    });
  }

  try {
    connection = await createConnection({
      ...options, connectTimeout: 60000, supportBigNumbers: true, jsonStrings: true, namedPlaceholders: false,
      flags: ["CONNECT_WITH_DB"], typeCast,
    });
  } catch (error) {
    stop(`cannot connect to the database (${error.code})`);
  }

  let code = 1;
  let ours = false; // true when the database was empty, so its tables are the ones of this test
  try {
    const [found] = await connection.query(
      "SELECT COUNT(*) AS `total` FROM `information_schema`.`TABLES` WHERE `TABLE_SCHEMA` = DATABASE()");
    if (found[0].total !== 0) {
      console.error("The database is not empty, so nothing was changed. This test creates and drops tables: give it "
        + "an empty one, for example `CREATE DATABASE wardlock_test`.");
    } else if (!interrupted) {
      ours = true;
      code = await serve();
    }
  } catch (error) {
    console.error(error.message);
    code = 1;
  }
  try {
    if (ours) await connection.query(DROP);
    await connection.end();
  } catch (error) {
    console.error(`the test tables could not be removed: ${error.message}`);
    code = 1;
  }
  process.exitCode = interrupted ? 130 : code;
}

await main();
