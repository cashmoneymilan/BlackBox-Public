// Supply the two Roku platform objects absent from the off-device brs runner.
// Everything from source matching through the progress checkpoint runs in BRS.
const {createHash} = require("node:crypto")
const brs = require("../../build/roku-tools/node_modules/brs")
const {BrsComponent, BrsString, BrsInvalid, Callable, Int32, ValueKind: K, StdlibArgument, extendBrsObjects} = brs.types

function method(name, arg, returns, run) {
    return new Callable(name, {
        signature: {args: [new StdlibArgument("value", arg)], returns},
        impl: (_, value) => run(value)
    })
}
function component(name, methods) {
    const instance = new BrsComponent(name)
    instance.kind = K.Object
    instance.equalTo = other => brs.types.BrsBoolean.from(other === instance)
    instance.registerMethods({[name]: methods})
    return instance
}
extendBrsObjects([
    ["roByteArray", () => {
        const bytes = component("roByteArray", [
            method("fromAsciiString", K.String, K.Void, input => {
                bytes.data = Buffer.from(input.value)
                return BrsInvalid.Instance
            })
        ])
        return bytes
    }],
    ["roEVPDigest", () => component("roEVPDigest", [
        method("setup", K.String, K.Int32, name => new Int32(name.value === "sha256" ? 0 : 1)),
        method("process", K.Object, K.String, bytes => new BrsString(createHash("sha256").update(bytes.data).digest("hex")))
    ])]
])

let result = ""
brs.execute(["Roku/source/Catalog.brs", "Roku/components/Playback.brs", "Roku/tests/SourceFlow.brs"], {
    root: "Roku",
    stdout: {write: chunk => {result += chunk}}
}).then(() => {
    if (!result.includes("PASS Roku playback flow")) throw Error("Roku playback flow failed: " + result)
    const record = result.split("\n").find(line => line.startsWith("RESUME "))
    const progress = JSON.parse(record.slice("RESUME ".length))
    require("node:fs").mkdirSync("build/tv-checks", {recursive:true})
    require("node:fs").writeFileSync("build/tv-checks/roku-progress.json", JSON.stringify(progress))
    console.log("PASS Roku playback flow")
}).catch(error => { console.error(error); process.exitCode = 1 })
