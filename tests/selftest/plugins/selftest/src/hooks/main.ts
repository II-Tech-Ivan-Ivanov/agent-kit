// selftest toy hooks entry: node hooks/main.mjs <event> <check> (the real plugins' shape).
import { runToys } from "../toy.ts";
import toyConfig from "./toy-config.ts";
import toyDeny from "./toy-deny.ts";
import toyStop from "./toy-stop.ts";

runToys({ "toy-config": toyConfig, "toy-deny": toyDeny, "toy-stop": toyStop });
