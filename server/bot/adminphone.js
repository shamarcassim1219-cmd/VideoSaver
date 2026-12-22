// The phones that may use the Shamar admin app, each with its own password (tools/vps.sh adminphone ...):
//   node adminphone.js add <base64 name>   |   list   |   remove <id>
// Talks to the running server, so nothing has to be restarted.
const [cmd, arg = ''] = process.argv.slice(2)
const call = async (body) => {
  const r = await fetch(`http://127.0.0.1:${process.env.PORT || 3000}/admin/phones`, {
    method: body ? 'POST' : 'GET',
    headers: { 'x-admin-key': process.env.ADMIN_KEY || '', 'content-type': 'application/json' },
    ...(body ? { body: JSON.stringify(body) } : {}),
  })
  const j = await r.json()
  if (!r.ok) throw new Error(j.message || j.error || 'HTTP ' + r.status)
  return j
}
try {
  const out = cmd === 'add' ? await call({ name: Buffer.from(arg, 'base64').toString('utf8') })
    : cmd === 'remove' ? await call({ delete: arg })
    : await call()
  if (out.key) console.log(`Password for this phone (shown only once):\n\n   ${out.key}\n`)
  for (const p of out.phones) console.log(`${p.id}  ${p.name}  ${new Date(p.created).toISOString().slice(0, 10)}  alerts: ${p.alerts ? 'on' : 'not yet'}`)
  if (!out.phones.length) console.log('No phones yet.')
} catch (e) { console.log('FAILED: ' + e.message); process.exitCode = 1 }
