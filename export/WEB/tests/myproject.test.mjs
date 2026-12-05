import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pathToFileURL } from 'node:url';

const { default: createModule } = await import(pathToFileURL(process.env.WEB_MODULE).href);
const module = await createModule();

test('helloWorldMessage greets the world', () => {
    assert.equal(module.helloWorldMessage(), 'Hello, World!');
});
