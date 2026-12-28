import test from "node:test"
import assert from "node:assert/strict"
import {pictureHandler} from "./store.mjs"

function setup() {
  const data = new Map()
  const handle = pictureHandler({
    async read(key) { return data.get(key) },
    async write(key,value,etag) {
      if (data.get(key)?.etag !== etag) throw Error("precondition failed")
      data.set(key, {value, etag: String(value.revision)})
    }
  }, auth => auth === "test",new Set(["spy","mask","cap","cast0","initial"]))
  return async (body, auth="test") => {
    let status
    return handle({body,method:"POST",headers:{authorization:auth}},{
      setHeader(){}, status(n){status=n;return this}, end(){return status},
      json(value){assert.equal(status,200);return value}
    })
  }
}

const viewer = "a".repeat(64)
test("Roku seeds once, two TV clients refresh, stale offline write loses, reset travels",async()=>{
  const send=setup()
  assert.deepEqual(await send({viewer}),{revision:0,picture:""})
  const first=await send({viewer,base:0,picture:"spy"})
  assert.deepEqual(first,{revision:1,picture:"spy"})
  assert.deepEqual(await send({viewer,base:0,picture:"mask"}),first)
  const changed=await send({viewer,base:1,picture:"cap"})
  assert.equal(changed.revision,2)
  assert.deepEqual(await send({viewer}),changed)
  assert.deepEqual(await send({viewer,base:1,picture:"cast0"}),changed)
  assert.deepEqual(await send({viewer:"b".repeat(64)}),{revision:0,picture:""})
  assert.deepEqual(await send({viewer,base:2,picture:"initial"}),{revision:3,picture:"initial"})
})
test("two simultaneous changes converge without lost updates",async()=>{
  const send=setup()
  for (const base of [0,1]) {
    const [a,b]=await Promise.all((base?["cap","cast0"]:["spy","mask"]).map(picture=>send({viewer,base,picture})))
    assert.deepEqual(a,b)
    assert.equal(a.revision,base+1)
    assert.deepEqual(await send({viewer}),a)
  }
})
test("rejects catalogue readers, raw identities, extra metadata and arbitrary images",async()=>{
  const send=setup()
  assert.equal(await send({viewer},"read-only"),404)
  for(const body of [{viewer:"local"},{viewer, history:[]},{viewer,base:0,picture:"https://invalid.invalid/"}]) {
    assert.equal(await send(body),400)
  }
})
