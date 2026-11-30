import {
  afterEach,
  assert,
  clearStore,
  describe,
  newMockEvent,
  test,
} from "matchstick-as";
import { Address, BigInt, Bytes, ethereum } from "@graphprotocol/graph-ts";
import {
  NewClone as NewCloneV5,
  NewBeaconProxy as NewBeaconProxyV5,
} from "../generated/CloneFactoryV5/CloneFactoryV5";
import {
  NewClone as NewCloneV6,
  NewBeaconProxy as NewBeaconProxyV6,
  NewRegistryBeaconProxy as NewRegistryBeaconProxyV6,
} from "../generated/CloneFactoryV6/CloneFactoryV6";
import {
  NewClone as NewCloneV7,
  NewBeaconProxy as NewBeaconProxyV7,
  NewRegistryBeaconProxy as NewRegistryBeaconProxyV7,
} from "../generated/CloneFactoryV7/CloneFactoryV7";
import {
  handleCloneFactoryV5NewBeaconProxy,
  handleCloneFactoryV5NewClone,
  handleCloneFactoryV6NewBeaconProxy,
  handleCloneFactoryV6NewClone,
  handleCloneFactoryV6NewRegistryBeaconProxy,
  handleCloneFactoryV7NewBeaconProxy,
  handleCloneFactoryV7NewClone,
  handleCloneFactoryV7NewRegistryBeaconProxy,
} from "../src/cloneFactory";

const FACTORY = Address.fromString("0xda3f8841b3f6640ab623050fbba9badc0ccd11b0");
const SENDER = Address.fromString("0x00000000000000000000000000000000000000ca");
const A = Address.fromString("0x00000000000000000000000000000000000000a1");
const B = Address.fromString("0x00000000000000000000000000000000000000b2");
const C = Address.fromString("0x00000000000000000000000000000000000000c3");
const D = Address.fromString("0x00000000000000000000000000000000000000d4");
const SALT = Bytes.fromHexString(
  "0x0000000000000000000000000000000000000000000000000000000000000011",
);
const NAME = Bytes.fromHexString(
  "0x0000000000000000000000000000000000000000000000000000000000000022",
);
const DATA = Bytes.fromHexString("0xdeadbeef");
const TX = Bytes.fromHexString(
  "0x00000000000000000000000000000000000000000000000000000000000000e5",
);
const BLOCK = BigInt.fromI32(1234567);
const TIME = BigInt.fromI32(1700000001);

function param(name: string, value: ethereum.Value): ethereum.EventParam {
  return new ethereum.EventParam(name, value);
}

function addr(a: Address): ethereum.Value {
  return ethereum.Value.fromAddress(a);
}

function mock(params: ethereum.EventParam[], logIndex: i32): ethereum.Event {
  let event = newMockEvent();
  event.address = FACTORY;
  event.parameters = params;
  event.logIndex = BigInt.fromI32(logIndex);
  event.block.number = BLOCK;
  event.block.timestamp = TIME;
  event.transaction.hash = TX;
  return event;
}

function id(event: ethereum.Event): string {
  return event.transaction.hash.concatI32(event.logIndex.toI32()).toHexString();
}

function cloneEvent(logIndex: i32): ethereum.Event {
  return mock(
    [
      param("sender", addr(SENDER)),
      param("implementation", addr(A)),
      param("clone", addr(B)),
      param("salt", ethereum.Value.fromFixedBytes(SALT)),
      param("data", ethereum.Value.fromBytes(DATA)),
    ],
    logIndex,
  );
}

function beaconProxyEvent(logIndex: i32): ethereum.Event {
  return mock(
    [
      param("sender", addr(SENDER)),
      param("beacon", addr(C)),
      param("proxy", addr(D)),
      param("salt", ethereum.Value.fromFixedBytes(SALT)),
      param("data", ethereum.Value.fromBytes(DATA)),
    ],
    logIndex,
  );
}

function registryEvent(logIndex: i32): ethereum.Event {
  return mock(
    [
      param("sender", addr(SENDER)),
      param("registry", addr(A)),
      param("authority", addr(B)),
      param("beaconName", ethereum.Value.fromFixedBytes(NAME)),
      param("beacon", addr(C)),
      param("proxy", addr(D)),
      param("salt", ethereum.Value.fromFixedBytes(SALT)),
      param("data", ethereum.Value.fromBytes(DATA)),
    ],
    logIndex,
  );
}

function assertLog(e: string, event: ethereum.Event, version: string): void {
  let key = id(event);
  assert.entityCount(e, 1);
  assert.fieldEquals(e, key, "factory", FACTORY.toHexString());
  assert.fieldEquals(e, key, "sender", SENDER.toHexString());
  assert.fieldEquals(e, key, "salt", SALT.toHexString());
  assert.fieldEquals(e, key, "data", DATA.toHexString());
  assert.fieldEquals(e, key, "blockNumber", BLOCK.toString());
  assert.fieldEquals(e, key, "timestamp", TIME.toString());
  assert.fieldEquals(e, key, "transactionHash", TX.toHexString());
  assert.entityCount("Factory", 1);
  assert.fieldEquals("Factory", FACTORY.toHexString(), "version", version);
}

function assertNewClone(event: ethereum.Event, version: string): void {
  let e = "NewClone";
  assertLog(e, event, version);
  assert.fieldEquals(e, id(event), "implementation", A.toHexString());
  assert.fieldEquals(e, id(event), "clone", B.toHexString());
  assert.entityCount("NewBeaconProxy", 0);
  assert.entityCount("NewRegistryBeaconProxy", 0);
}

function assertNewBeaconProxy(event: ethereum.Event, version: string): void {
  let e = "NewBeaconProxy";
  assertLog(e, event, version);
  assert.fieldEquals(e, id(event), "beacon", C.toHexString());
  assert.fieldEquals(e, id(event), "proxy", D.toHexString());
  assert.entityCount("NewClone", 0);
  assert.entityCount("NewRegistryBeaconProxy", 0);
}

function assertNewRegistryBeaconProxy(
  event: ethereum.Event,
  version: string,
): void {
  let e = "NewRegistryBeaconProxy";
  assertLog(e, event, version);
  assert.fieldEquals(e, id(event), "registry", A.toHexString());
  assert.fieldEquals(e, id(event), "authority", B.toHexString());
  assert.fieldEquals(e, id(event), "beaconName", NAME.toHexString());
  assert.fieldEquals(e, id(event), "beacon", C.toHexString());
  assert.fieldEquals(e, id(event), "proxy", D.toHexString());
  assert.entityCount("NewClone", 0);
  assert.entityCount("NewBeaconProxy", 0);
}

describe("clone factory events", () => {
  afterEach(() => {
    clearStore();
  });

  test("V5 NewClone records every field against a V5 factory", () => {
    let event = cloneEvent(3);
    handleCloneFactoryV5NewClone(changetype<NewCloneV5>(event));
    assertNewClone(event, "V5");
  });

  test("V5 NewBeaconProxy records every field against a V5 factory", () => {
    let event = beaconProxyEvent(3);
    handleCloneFactoryV5NewBeaconProxy(changetype<NewBeaconProxyV5>(event));
    assertNewBeaconProxy(event, "V5");
  });

  test("V6 NewClone records every field against a V6 factory", () => {
    let event = cloneEvent(3);
    handleCloneFactoryV6NewClone(changetype<NewCloneV6>(event));
    assertNewClone(event, "V6");
  });

  test("V6 NewBeaconProxy records every field against a V6 factory", () => {
    let event = beaconProxyEvent(3);
    handleCloneFactoryV6NewBeaconProxy(changetype<NewBeaconProxyV6>(event));
    assertNewBeaconProxy(event, "V6");
  });

  test("V6 NewRegistryBeaconProxy records every field against a V6 factory", () => {
    let event = registryEvent(3);
    handleCloneFactoryV6NewRegistryBeaconProxy(
      changetype<NewRegistryBeaconProxyV6>(event),
    );
    assertNewRegistryBeaconProxy(event, "V6");
  });

  test("V7 NewClone records every field against a V7 factory", () => {
    let event = cloneEvent(3);
    handleCloneFactoryV7NewClone(changetype<NewCloneV7>(event));
    assertNewClone(event, "V7");
  });

  test("V7 NewBeaconProxy records every field against a V7 factory", () => {
    let event = beaconProxyEvent(3);
    handleCloneFactoryV7NewBeaconProxy(changetype<NewBeaconProxyV7>(event));
    assertNewBeaconProxy(event, "V7");
  });

  test("V7 NewRegistryBeaconProxy records every field against a V7 factory", () => {
    let event = registryEvent(3);
    handleCloneFactoryV7NewRegistryBeaconProxy(
      changetype<NewRegistryBeaconProxyV7>(event),
    );
    assertNewRegistryBeaconProxy(event, "V7");
  });

  test("two logs in one transaction are two entities", () => {
    let first = cloneEvent(3);
    let second = cloneEvent(4);
    handleCloneFactoryV7NewClone(changetype<NewCloneV7>(first));
    handleCloneFactoryV7NewClone(changetype<NewCloneV7>(second));
    assert.entityCount("NewClone", 2);
    assert.fieldEquals("NewClone", id(first), "clone", B.toHexString());
    assert.fieldEquals("NewClone", id(second), "clone", B.toHexString());
  });

  test("the first event fixes a factory's version", () => {
    handleCloneFactoryV7NewClone(changetype<NewCloneV7>(cloneEvent(3)));
    handleCloneFactoryV5NewClone(changetype<NewCloneV5>(cloneEvent(4)));
    assert.entityCount("Factory", 1);
    assert.fieldEquals("Factory", FACTORY.toHexString(), "version", "V7");
  });
});
