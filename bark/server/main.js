// VadoGram Bark server for Cloudflare Workers.
//
// Based on Bark-Worker by cwxiaos (https://github.com/cwxiaos/bark-worker, GPL-3.0), a Bark server
// that sends notifications straight to Apple, so no third-party Bark server sees them.
// VadoGram adds one route at the end of this file: /vadogram/<subscription>, a Telegram Web Push
// endpoint. Telegram encrypts each push for that endpoint; this worker decrypts it (RFC 8291, the
// keys travel in the endpoint address, nothing is stored) and shows it through the Bark app.
// The web push decryption is adapted from the AyuGram iOS push relay by mapix (GPL-2.0).

export default {
    async fetch(request, env, ctx) {
        return await handleRequest(request, env, ctx)
    }
}

async function handleRequest(request, env, ctx) {
    const allowNewDevice = env.ALLOW_NEW_DEVICE !== undefined ? (env.ALLOW_NEW_DEVICE === 'false' ? false : Boolean(env.ALLOW_NEW_DEVICE)) : true
    const allowQueryNums = env.ALLOW_QUERY_NUMS !== undefined ? (env.ALLOW_QUERY_NUMS === 'false' ? false : Boolean(env.ALLOW_QUERY_NUMS)) : true
    const rootPath = env.ROOT_PATH || '/'
    const basicAuth = env.BASIC_AUTH

    const db = new Database(env)
    ctx.waitUntil(db.cleanupExpiredSessions())

    const { searchParams, pathname } = new URL(request.url)
    const handler = new Handler(db, { allowNewDevice, allowQueryNums })
    const realPathname = pathname.replace((new RegExp('^' + rootPath.replace(/[-[\]{}()*+?.,\\^$|#\s]/g, '\\$&'))), '/')

    // VadoGram: Telegram web push relay (see the end of this file)
    const vadoGramResponse = await vadoGramRoute(request, realPathname, searchParams, handler, ctx, env)
    if (vadoGramResponse) {
        return vadoGramResponse
    }

    switch (realPathname) {
        case '/register': {
            const contentType = request.headers.get('content-type') || ''
            let requestBody = {}
            
            try {
                if (contentType.includes('application/json')) {
                    const body = await request.json()
                    Object.keys(body).forEach(key => { requestBody[key.toLowerCase()] = body[key] })
                } else if (contentType.includes('application/x-www-form-urlencoded')) {
                    const formData = await request.formData()
                    formData.forEach((value, key) => { requestBody[key.toLowerCase()] = value })
                } else {
                    searchParams.forEach((value, key) => { requestBody[key.toLowerCase()] = value })
                }
            } catch (error) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': `request bind failed: ${error}`,
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            return handler.register(requestBody)
        }
        case '/ping': {
            return handler.ping(searchParams)
        }
        case '/healthz': {
            return handler.healthz(searchParams)
        }
        case '/info': {
            if (!util.validateBasicAuth(request, basicAuth)) {
                return new Response('Unauthorized', {
                    status: 401,
                    headers: {
                        'content-type': 'text/plain',
                        'WWW-Authenticate': 'Basic realm="Bark"',
                    }
                })
            }
            return handler.info(searchParams)
        }
        case '/mcp': {
            if (!util.validateBasicAuth(request, basicAuth)) {
                return new Response('Unauthorized', {
                    status: 401,
                    headers: {
                        'content-type': 'text/plain',
                        'WWW-Authenticate': 'Basic realm="Bark"',
                    }
                })
            }
            return handler.mcp(request, undefined)
        }
        default: {
            const pathParts = realPathname.split('/')

            if (pathParts[1]) {
                if (pathParts[1] === 'register') {
                    return handler.registerCheck(pathParts[2])
                }

                if (!util.validateBasicAuth(request, basicAuth)) {
                    return new Response('Unauthorized', {
                        status: 401,
                        headers: {
                            'content-type': 'text/plain',
                            'WWW-Authenticate': 'Basic',
                        }
                    })
                }

                if (pathParts[1] === 'mcp') {
                    return handler.mcp(request, pathParts[2])
                }

                const contentType = request.headers.get('content-type') || ''
                let requestBody = {}

                try {
                    if (contentType.includes('application/json')) {
                        requestBody = await request.json()

                        requestBody = Object.keys(requestBody).reduce((obj, key) => {
                            obj[key.toLowerCase()] = requestBody[key]
                            return obj
                        }, {})
                    } else if (contentType.includes('application/x-www-form-urlencoded')) {
                        const formData = await request.formData()
                        formData.forEach((value, key) => { requestBody[key.toLowerCase()] = value })

                        try {
                            if (requestBody.title) {
                                requestBody.title = decodeURIComponent(requestBody.title.replaceAll('\+', '%20'))
                            }

                            if (requestBody.subtitle) {
                                requestBody.subtitle = decodeURIComponent(requestBody.subtitle.replaceAll('\+', '%20'))
                            }

                            if (requestBody.body) {
                                requestBody.body = decodeURIComponent(requestBody.body.replaceAll('\+', '%20'))
                            }

                            if (requestBody.markdown) {
                                requestBody.markdown = decodeURIComponent(requestBody.markdown.replaceAll('\+', '%20'))
                            }
                        } catch (error) {
                            return new Response(JSON.stringify({
                                'code': 500,
                                'message': `url path parse failed: ${error}`,
                                'timestamp': util.getTimestamp(),
                            }), {
                                status: 500,
                                headers: {
                                    'content-type': 'application/json',
                                }
                            })
                        }
                    } else {
                        searchParams.forEach((value, key) => { requestBody[key.toLowerCase()] = value })

                        if (pathParts.length === 3) {
                            requestBody.body = pathParts[2]
                        } else if (pathParts.length === 4) {
                            requestBody.title = pathParts[2]
                            requestBody.body = pathParts[3]
                        } else if (pathParts.length === 5) {
                            requestBody.title = pathParts[2]
                            requestBody.subtitle = pathParts[3]
                            requestBody.body = pathParts[4]
                        } else if (pathParts.length > 5) {
                            return new Response(JSON.stringify({
                                'code': 404,
                                'message': `Cannot ${request.method} ${realPathname}`,
                                'timestamp': util.getTimestamp(),
                            }), {
                                status: 404,
                                headers: {
                                    'content-type': 'application/json',
                                }
                            })
                        }

                        try {
                            if (requestBody.title) {
                                requestBody.title = decodeURIComponent(requestBody.title.replaceAll('\+', '%20'))
                            }

                            if (requestBody.subtitle) {
                                requestBody.subtitle = decodeURIComponent(requestBody.subtitle.replaceAll('\+', '%20'))
                            }

                            if (requestBody.body) {
                                requestBody.body = decodeURIComponent(requestBody.body.replaceAll('\+', '%20'))
                            }

                            if (requestBody.markdown) {
                                requestBody.markdown = decodeURIComponent(requestBody.markdown.replaceAll('\+', '%20'))
                            }
                        } catch (error) {
                            return new Response(JSON.stringify({
                                'code': 500,
                                'message': `url path parse failed: ${error}`,
                                'timestamp': util.getTimestamp(),
                            }), {
                                status: 500,
                                headers: {
                                    'content-type': 'application/json',
                                }
                            })
                        }
                    }

                    if (requestBody.device_keys && typeof requestBody.device_keys === 'string') {
                        if (requestBody.device_keys.startsWith('[') || requestBody.device_keys.endsWith(']')) {
                            requestBody.device_keys = JSON.parse(requestBody.device_keys)
                        } else {
                            requestBody.device_keys = (decodeURIComponent(requestBody.device_keys).trim()).split(',').map(item => item.replace(/['"]/g, '').trim())
                        }

                        if (typeof requestBody.device_keys === 'string') {
                            requestBody.device_keys = [requestBody.device_keys]
                        }
                    }
                } catch (error) {
                    return new Response(JSON.stringify({
                        'code': 400,
                        'message': `request bind failed: ${error}`,
                        'timestamp': util.getTimestamp(),
                    }), {
                        status: 400,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }

                if (requestBody.device_keys && requestBody.device_keys.length > 0) {
                    return new Response(JSON.stringify({
                        'code': 200,
                        'message': 'success',
                        'data': await Promise.all(requestBody.device_keys.map(async (device_key) => {
                            if (!device_key) {
                                return {
                                    code: 400,
                                    message: 'device key is empty',
                                    device_key: device_key,
                                }
                            }

                            const response = await handler.push({ ...requestBody, device_key })
                            const responseBody = await response.json()
                            return {
                                code: response.status,
                                message: responseBody.message,
                                device_key: device_key,
                            }
                        })),
                        'timestamp': util.getTimestamp(),
                    }), {
                        status: 200,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }

                if (realPathname != '/push') {
                    requestBody.device_key = pathParts[1]
                }

                if (!requestBody.device_key) {
                    return new Response(JSON.stringify({
                        'code': 400,
                        'message': 'device key is empty',
                        'timestamp': util.getTimestamp(),
                    }), {
                        status: 400,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }

                return handler.push(requestBody)
            }

            if (realPathname === '/') {
                return new Response('ok', {
                    status: 200,
                    headers: {
                        'content-type': 'text/plain',
                    }
                })
            }

            return new Response(JSON.stringify({
                'code': 404,
                'message': `Cannot ${request.method} ${realPathname}`,
                'timestamp': util.getTimestamp(),
            }), {
                status: 404,
                headers: {
                    'content-type': 'application/json',
                }
            })
        }
    }
}

class Handler {
    constructor(db, options) {
        this.version = 'v2.3.6'
        this.build = '2026-11-29 00:25:39'
        this.arch = 'js'
        this.commit = '1708a0ff9a1153c5570402970f4373ae938f700b'
        this.allowNewDevice = options.allowNewDevice
        this.allowQueryNums = options.allowQueryNums

        this.register = async (parameters) => {
            const deviceToken = parameters.device_token || parameters.devicetoken
            let key = parameters.device_key || parameters.key
            const deviceType = (parameters.device_type || 'ios').toLowerCase()

            if (!deviceToken) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': 'device token is empty',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            if (deviceToken.length > 160) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': 'device token is invalid',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            if (deviceType !== 'ios' && deviceType !== 'watchos') {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': `invalid device type: ${parameters.device_type}`,
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json'
                    }
                })
            }

            if (!(key && await db.deviceTokenByKey(key) != undefined)) {
                if (this.allowNewDevice) {
                    key = await util.newShortUUID()
                } else {
                    return new Response(JSON.stringify({
                        'code': 500,
                        'message': 'device registration failed: register disabled',
                    }), {
                        status: 500,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }
            }

            await db.saveDeviceTokenByKey(key, deviceToken, deviceType)

            return new Response(JSON.stringify({
                'code': 200,
                'message': 'success',
                'timestamp': util.getTimestamp(),
                'data': {
                    'key': key,
                    'device_key': key,
                    'device_token': deviceToken,
                    'device_type': deviceType,
                },
            }), {
                status: 200,
                headers: {
                    'content-type': 'application/json',
                }
            })
        }

        this.registerCheck = async (parameters) => {
            if (!parameters) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': 'device key is empty',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json'
                    }
                })
            }

            const deviceInfo = await db.deviceTokenByKey(parameters)
            
            if (deviceInfo === undefined) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': `failed to get [${parameters}] device token from database`,
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            if (!deviceInfo.token) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': 'device token invalid',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            return new Response(JSON.stringify({
                'code': 200,
                'message': 'success',
                'timestamp': util.getTimestamp(),
            }), {
                status: 200,
                headers: { 'content-type': 'application/json' }
            })
        }

        this.ping = async (parameters) => {
            return new Response(JSON.stringify({
                'code': 200,
                'message': 'pong',
                'timestamp': util.getTimestamp(),
            }), {
                status: 200,
                headers: {
                    'content-type': 'application/json',
                }
            })
        }

        this.healthz = async (parameters) => {
            return new Response('ok', {
                status: 200,
                headers: {
                    'content-type': 'text/plain',
                }
            })
        }

        this.info = async (parameters) => {
            if (this.allowQueryNums) {
                this.devices = await db.countAll()
            }

            return new Response(JSON.stringify({
                'version': this.version,
                'build': this.build,
                'arch': this.arch,
                'commit': this.commit,
                'devices': this.devices,
            }), {
                status: 200,
                headers: {
                    'content-type': 'application/json',
                }
            })
        }

        this.push = async (parameters) => {
            const deviceInfo = await db.deviceTokenByKey(parameters.device_key)

            if (deviceInfo === undefined) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': `failed to get device token: failed to get [${parameters.device_key}] device token from database`,
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            if (!deviceInfo.token) {
                return new Response(JSON.stringify({
                    'code': 400,
                    'message': 'failed to get device token: device token invalid',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 400,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            const title = parameters.title || undefined
            const subtitle = parameters.subtitle || undefined
            const body = parameters.body || undefined

            let sound = parameters.sound || undefined
            if (sound) {
                if (!sound.endsWith('.caf')) {
                    sound += '.caf'
                }
            } else {
                sound = '1107'
            }

            const group = parameters.group || undefined
            const call = parameters.call || undefined
            const isArchive = parameters.isarchive || undefined
            const icon = parameters.icon || undefined
            const ciphertext = parameters.ciphertext || undefined
            const level = parameters.level || undefined
            const volume = parameters.volume || undefined
            const url = parameters.url || undefined
            const image = parameters.image || undefined
            const copy = parameters.copy || undefined
            const badge = parameters.badge?.toString()
            const autoCopy = parameters.autocopy || undefined
            const action = parameters.action || undefined
            const iv = parameters.iv || undefined
            const id = parameters.id || undefined
            const _delete = parameters.delete || undefined
            const markdown = parameters.markdown || undefined
            const ttl = parameters.ttl || undefined

            // https://developer.apple.com/documentation/usernotifications/generating-a-remote-notification
            const aps = {
                'aps': (_delete) ? {
                    'content-available': 1,
                    'mutable-content': 1,
                } : {
                    'alert': {
                        'title': title,
                        'subtitle': subtitle,
                        'body': (!title && !subtitle && !body) ? 'Empty Message' : body,
                        'launch-image': undefined,
                        'title-loc-key': undefined,
                        'title-loc-args': undefined,
                        'subtitle-loc-key': undefined,
                        'subtitle-loc-args': undefined,
                        'loc-key': undefined,
                        'loc-args': undefined,
                    },
                    'badge': undefined,
                    'sound': sound,
                    'thread-id': group,
                    'category': 'myNotificationCategory',
                    'content-available': undefined,
                    'mutable-content': 1,
                    'target-content-id': undefined,
                    'interruption-level': undefined,
                    'relevance-score': undefined,
                    'filter-criteria': undefined,
                    'stale-date': undefined,
                    'content-state': undefined,
                    'timestamp': undefined,
                    'event': undefined,
                    'dimissal-date': undefined,
                    'attributes-type': undefined,
                    'attributes': undefined,
                },
                // ExtParams
                'group': group,
                'call': call,
                'isarchive': isArchive,
                'icon': icon,
                'ciphertext': ciphertext,
                'level': level,
                'volume': volume,
                'url': url,
                'copy': copy,
                'badge': badge,
                'autocopy': autoCopy,
                'action': action,
                'iv': iv,
                'image': image,
                'id': id,
                'delete': _delete,
                'markdown': markdown,
                'ttl': ttl,
            }

            const apns = new APNs(db)

            const headers = {
                'apns-topic':  (deviceInfo.type === 'watchos') ? apns.WATCH_TOPIC : apns.TOPIC,
                'apns-id': undefined,
                'apns-collapse-id': id,
                'apns-priority': undefined,
                'apns-expiration': undefined,
                'apns-push-type': (_delete) ? 'background' : 'alert',
            }
            
            const response = await apns.push(deviceInfo.token, headers, aps)

            if (response.status === 200) {
                return new Response(JSON.stringify({
                    'code': 200,
                    'message': 'success',
                    'timestamp': util.getTimestamp(),
                }), {
                    status: 200,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            } else {
                let message
                const responseText = await response.text()

                try {
                    message = JSON.parse(responseText).reason
                } catch (err) {
                    message = responseText
                }

                if ((response.status === 410) || ((response.status === 400) && (message.includes('BadDeviceToken')))) {
                    await db.saveDeviceTokenByKey(parameters.device_key, '', deviceInfo.type)
                }

                return new Response(JSON.stringify({
                    'code': response.status,
                    'message': `push failed: ${message}`,
                    'timestamp': util.getTimestamp(),
                }), {
                    status: response.status,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }
        }

        this.mcp = async (request, deviceKey) => {
            if (request.method === 'DELETE') {
                const sessionId = request.headers.get('mcp-session-id')
                if (sessionId) {
                    await db.deleteSessionBySessionID(sessionId)
                }
                return new Response(null, {
                    status: 200
                })
            }

            if (request.method !== 'POST') {
                return new Response(JSON.stringify({
                    'jsonrpc': '2.0',
                    'id': null,
                    'error': {
                        'code': -32700,
                        'message': 'Method not allowed',
                    }
                }), {
                    status: 200,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            let body = {}
            try {
                body = await request.json()
            } catch (err) {
                return new Response(JSON.stringify({
                    'jsonrpc': '2.0',
                    'id': null,
                    'error': {
                        'code': -32700,
                        'message': 'request body is not valid json',
                    }
                }), {
                    status: 200,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            const {
                jsonrpc,
                id,
                method,
                params,
            } = body

            if (jsonrpc !== '2.0') {
                return new Response(JSON.stringify({
                    'jsonrpc': '2.0',
                    'id': id || null,
                    'error': {
                        'code': -32600,
                        'message': 'Invalid Request',
                    }
                }), {
                    status: 200,
                    headers: {
                        'content-type': 'application/json',
                    }
                })
            }

            switch (method) {
                case 'initialize': {
                    const sessionId = await util.newMCPSessionUUID()
                    await db.saveSessionBySessionID(sessionId, deviceKey, true, null)

                    return new Response(JSON.stringify({
                        'jsonrpc': '2.0',
                        'id': id,
                        'result': {
                            'protocolVersion': '2025-03-26',
                            'capabilities': {
                                'tools': {
                                    'listChanged': true,
                                },
                            },
                            'serverInfo': {
                               'name': deviceKey ? 'Bark MCP Server (Specific)' : 'Bark MCP Server',
                                'version': this.version,
                            },
                        }
                    }), {
                        status: 200,
                        headers: {
                            'content-type': 'application/json',
                            'mcp-session-id': sessionId,
                        }
                    })
                }
                case 'notifications/initialized': {
                    const sessionId = request.headers.get('mcp-session-id')
                    const session = await db.sessionBySessionID(sessionId)
                    
                    if (!session) {
                        return new Response(null, {
                            status: 400
                        })
                    }
                    
                    await db.saveSessionBySessionID(session.id, session.device_key, true, undefined)

                    return new Response(null, {
                        status: 202
                    })
                }
                case 'tools/list': {
                    const sessionId = request.headers.get('mcp-session-id')
                    const session = await db.sessionBySessionID(sessionId)
                    
                    if (!session) {
                        return new Response('Invalid session ID', {
                            status: 400,
                            headers: {
                                'content-type': 'text/plain',
                            }
                        })
                    }

                    await db.saveSessionBySessionID(session.id, session.device_key, true, undefined)

                    const sessionDeviceKey = session.device_key
                    const required = sessionDeviceKey ? [] : ['device_key']

                    const properties = {
                        'title':        { 'type': 'string', 'description': 'Notification title' },
                        'subtitle':     { 'type': 'string', 'description': 'Notification subtitle' },
                        'body':         { 'type': 'string', 'description': 'Notification content' },
                        'markdown':     { 'type': 'string', 'description': 'Markdown content, overrides body' },
                        'level':        { 'type': 'string', 'description': 'Notification level', 'enum': ['critical', 'active', 'timeSensitive', 'passive'] },
                        'volume':       { 'type': 'number', 'description': 'Alert volume (0–10)', 'minimum': 0, 'maximum': 10, 'default': 5 },
                        'badge':        { 'type': 'number', 'description': 'Badge number' },
                        'call':         { 'type': 'string', 'description': "Set to '1' to repeat ringtone" },
                        'sound':        { 'type': 'string', 'description': 'Notification sound name' },
                        'icon':         { 'type': 'string', 'description': 'Notification icon URL' },
                        'image':        { 'type': 'string', 'description': 'Notification image URL' },
                        'group':        { 'type': 'string', 'description': 'Notification group' },
                        'isArchive':    { 'type': 'string', 'description': "Set to '1' to archive, other value to skip" },
                        'ttl':          { 'type': 'number', 'description': 'Time to live in seconds for archived messages; expired items are automatically deleted' },
                        'url':          { 'type': 'string', 'description': 'Click action URL' },
                        'copy':         { 'type': 'string', 'description': 'Text to copy on copy action' },
                        'device_key': sessionDeviceKey ? undefined : { 'type': 'string', 'description': 'Device key' },
                    }

                    return new Response(JSON.stringify({
                        'jsonrpc': '2.0',
                        'id': id,
                        'result': {
                            'tools': [
                                {   
                                    'annotations': {
                                        'readOnlyHint': false,
                                        'destructiveHint': true,
                                        'idempotentHint': false,
                                        'openWorldHint': true
                                    },
                                    'name': 'notify',
                                    'description': 'Send a notification to a device via Bark',
                                    'inputSchema': {
                                        'type': 'object',
                                        'properties': properties,
                                        ...(required.length > 0 ? { required } : {})
                                    },
                                },
                            ]
                        }
                    }), {
                        status: 200,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }
                case 'tools/call': {
                    const sessionId = request.headers.get('mcp-session-id')
                    const session = await db.sessionBySessionID(sessionId)
                    
                    if (!session) {
                        return new Response('Invalid session ID', {
                            status: 400,
                            headers: {
                                'content-type': 'text/plain',
                            }
                        })
                    }

                    await db.saveSessionBySessionID(session.id, session.device_key, true, undefined)

                    const { name, arguments: args = {} } = params || {}

                    if (name !== 'notify') {
                        return new Response(JSON.stringify({
                            'jsonrpc': '2.0',
                            'id': id,
                            'error': {
                                'code': -32602,
                                'message': `tool '${name}' not found: tool not found`,
                            }
                        }), {
                            status: 200,
                            headers: {
                                'content-type': 'application/json',
                            }
                        })
                    }

                    const _deviceKey = session.device_key || args.device_key || ''
                    if (!_deviceKey) {
                        return new Response(JSON.stringify({
                            'jsonrpc': '2.0',
                            'id': id,
                            'result': {
                                'content': [
                                    {
                                        'type': 'text',
                                        'text': 'device_key is required',
                                    }
                                ],
                                'isError': true,
                            }
                        }), {
                            status: 200,
                            headers: {
                                'content-type': 'application/json',
                            }
                        })
                    }
                    
                    const parameters = { ...args, 'device_key': _deviceKey }
                    const pushParams = Object.keys(parameters).reduce((obj, key) => {
                        obj[key.toLowerCase()] = parameters[key]
                        return obj
                    }, {})

                    const response = await this.push(pushParams)
                    const responseBody = await response.json()

                    if (response.status === 200) {
                        return new Response(JSON.stringify({
                            'jsonrpc': '2.0',
                            'id': id,
                            'result': {
                                'content': [
                                    {
                                        'type': 'text',
                                        'text': 'Notification sent successfully',
                                    }
                                ]
                            }
                        }), {
                            status: 200,
                            headers: {
                                'content-type': 'application/json',
                            }
                        })
                    }

                    return new Response(JSON.stringify({
                        'jsonrpc': '2.0',
                        'id': id,
                        'result': {
                            'content': [
                                {
                                    'type': 'text',
                                    'text': `Failed to send notification: ${responseBody.message}`,
                                }
                            ],
                            'isError': true,
                        }
                    }), {
                        status: 200,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })

                }
                default: {
                    return new Response(JSON.stringify({
                        'jsonrpc': '2.0',
                        'id': id || null,
                        'error': {
                            'code': -32601,
                            'message': `Method not found: ${method}`,
                        }
                    }), {
                        status: 200,
                        headers: {
                            'content-type': 'application/json',
                        }
                    })
                }
            }
        }
    }
}

class APNs {
    constructor(db) {
        this.TOPIC = 'me.fin.bark'
        this.WATCH_TOPIC = 'me.fin.bark.watch'
        this.APNS_HOST_NAME = 'api.push.apple.com'

        const generateAuthToken = async () => {
            const TOKEN_KEY = `
            -----BEGIN PRIVATE KEY-----
            MIGTAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBHkwdwIBAQQg4vtC3g5L5HgKGJ2+
            T1eA0tOivREvEAY2g+juRXJkYL2gCgYIKoZIzj0DAQehRANCAASmOs3JkSyoGEWZ
            sUGxFs/4pw1rIlSV2IC19M8u3G5kq36upOwyFWj9Gi3Ejc9d3sC7+SHRqXrEAJow
            8/7tRpV+
            -----END PRIVATE KEY-----
            `

            // Parse private key
            const privateKeyPEM = TOKEN_KEY.replace('-----BEGIN PRIVATE KEY-----', '').replace('-----END PRIVATE KEY-----', '').replace(/\s/g, '')
            // Decode private key
            const privateKeyArrayBuffer = util.base64ToArrayBuffer(privateKeyPEM)
            const privateKey = await crypto.subtle.importKey('pkcs8', privateKeyArrayBuffer, { name: 'ECDSA', namedCurve: 'P-256', }, false, ['sign'])
            const TEAM_ID = '5U8LBRXG3A'
            const AUTH_KEY_ID = 'LH4T9V5U4R'
            // Generate the JWT token
            const JWT_ISSUE_TIME = util.getTimestamp()
            const JWT_HEADER = btoa(JSON.stringify({ alg: 'ES256', kid: AUTH_KEY_ID })).replace('+', '-').replace('/', '_').replace(/=+$/, '')
            const JWT_CLAIMS = btoa(JSON.stringify({ iss: TEAM_ID, iat: JWT_ISSUE_TIME })).replace('+', '-').replace('/', '_').replace(/=+$/, '')
            const JWT_HEADER_CLAIMS = JWT_HEADER + '.' + JWT_CLAIMS
            // Sign
            const jwtArray = new TextEncoder().encode(JWT_HEADER_CLAIMS)
            const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, privateKey, jwtArray)
            const signatureArray = new Uint8Array(signature)
            const JWT_SIGNED_HEADER_CLAIMS = btoa(String.fromCharCode(...signatureArray)).replace('+', '-').replace('/', '_').replace(/=+$/, '')
            const AUTHENTICATION_TOKEN = JWT_HEADER_CLAIMS + '.' + JWT_SIGNED_HEADER_CLAIMS

            return AUTHENTICATION_TOKEN
        }

        const getAuthToken = async () => {
            let authToken = await db.authorizationToken()

            if (authToken) {
                return await authToken
            }

            authToken = await generateAuthToken()
            await db.saveAuthorizationToken(authToken)

            return authToken
        }

        this.push = async (deviceToken, headers, aps) => {
            const AUTHENTICATION_TOKEN = await getAuthToken()

            return await fetch(`https://${this.APNS_HOST_NAME}/3/device/${deviceToken}`, {
                method: 'POST',
                headers: JSON.parse(JSON.stringify({
                    'apns-topic': headers['apns-topic'] || this.TOPIC,
                    'apns-id': headers['apns-id'] || undefined,
                    'apns-collapse-id': headers['apns-collapse-id'] || undefined,
                    'apns-priority': (headers['apns-priority'] > 0) ? headers['apns-priority'] : undefined,
                    'apns-expiration': headers['apns-expiration'] || util.getTimestamp() + 86400,
                    'apns-push-type': headers['apns-push-type'] || 'alert',
                    'authorization': `bearer ${AUTHENTICATION_TOKEN}`,
                    'content-type': 'application/json',
                })),
                body: JSON.stringify(aps),
            })
        }
    }
}

let cachedAuthToken = {}
let cachedDeviceInfo = {}
let cachedMCPSession = {}

class Database {
    constructor(env) {
        const db = env.database
        const isDatabaseInitialized = env.DATABASE_INITIALIZED_FLAG

        if (!isDatabaseInitialized) {
            db.exec('CREATE TABLE IF NOT EXISTS `devices` (`id` INTEGER PRIMARY KEY, `key` VARCHAR(255) NOT NULL, `token` VARCHAR(255) NOT NULL, `device_type` VARCHAR(20) DEFAULT \'ios\', `updated_at` INTEGER DEFAULT 0, UNIQUE (`key`))')
            try { db.exec('ALTER TABLE `devices` ADD COLUMN `device_type` VARCHAR(20) DEFAULT \'ios\'') } catch (error) {}
            try { db.exec('ALTER TABLE `devices` ADD COLUMN `updated_at` INTEGER DEFAULT 0') } catch (error) {}
            db.exec('CREATE TABLE IF NOT EXISTS `authorization` (`id` INTEGER PRIMARY KEY, `token` VARCHAR(255) NOT NULL, `time` VARCHAR(255) NOT NULL)')
            db.exec('CREATE TABLE IF NOT EXISTS `sessions` (`id` VARCHAR(64) PRIMARY KEY, `device_key` VARCHAR(255), `initialized` INTEGER DEFAULT 0, `created_at` INTEGER NOT NULL, `last_seen` INTEGER NOT NULL)')
        }

        this.countAll = async () => {
            const query = 'SELECT COUNT(*) as rowCount FROM `devices`'
            const result = await db.prepare(query).run()

            return (result.results[0] || { 'rowCount': -1 }).rowCount
        }

        this.deviceTokenByKey = async (key) => {
            const device_key = (key || '').replace(/[^a-zA-Z0-9]/g, '') || '_PLACE_HOLDER_'

            if (device_key && cachedDeviceInfo[device_key]) {
                return cachedDeviceInfo[device_key]
            }

            const query = 'SELECT `token`, `device_type` FROM `devices` WHERE `key` = ?'
            const result = await db.prepare(query).bind(device_key).run()

            if (result.results.length > 0) {
                const deviceInfo = {
                    'token': result.results[0].token,
                    'type': result.results[0].device_type || 'ios',
                }
                
                cachedDeviceInfo[device_key] = deviceInfo

                return deviceInfo
            }
            
            return undefined
        }

        this.saveDeviceTokenByKey = async (key, token, deviceType) => {
            const timestamp = util.getTimestamp()
            const device_token = (token || '').replace(/[^a-z0-9]/g, '') || ''
            const query = 'INSERT INTO `devices` (`key`, `token`, `device_type`, `updated_at`) VALUES (?, ?, ?, ?) ON CONFLICT(`key`) DO UPDATE SET `token` = EXCLUDED.`token`, `device_type` = EXCLUDED.`device_type`, `updated_at` = EXCLUDED.`updated_at`'
            const result = await db.prepare(query).bind(key, device_token, deviceType, timestamp).run()

            if (device_token === '') {
                delete cachedDeviceInfo[key]
            } else {
                cachedDeviceInfo[key] = {
                    'token': device_token,
                    'type': deviceType,
                }
            }

            return result
        }

        this.deleteDeviceByKey = async (key) => {
            const device_key = (key || '').replace(/[^a-zA-Z0-9]/g, '') || '_PLACE_HOLDER_'
            const query = 'DELETE FROM `devices` WHERE `key` = ?'
            const result = await db.prepare(query).bind(device_key).run()

            delete cachedDeviceInfo[device_key]

            return result
        }

        this.saveAuthorizationToken = async (token) => {
            const timestamp = util.getTimestamp()
            const query = 'INSERT INTO `authorization` (`id`, `token`, `time`) VALUES (1, ?, ?) ON CONFLICT(`id`) DO UPDATE SET `token` = EXCLUDED.`token`,`time` = EXCLUDED.`time`'
            const result = await db.prepare(query).bind(token, timestamp).run()

            cachedAuthToken = {
                'token': token,
                'timestamp': timestamp,
            }

            return result
        }

        this.authorizationToken = async () => {
            const timestamp = util.getTimestamp()
            if (cachedAuthToken && (timestamp - cachedAuthToken.timestamp < 3000)) {
                return cachedAuthToken.token
            }

            const query = 'SELECT `token`, `time` FROM `authorization` WHERE `id` = 1'
            const result = await db.prepare(query).run()

            if (result.results.length > 0) {
                const tokenTime = parseInt(result.results[0].time)

                if (timestamp - tokenTime <= 3000) {
                    cachedAuthToken = {
                        'token': result.results[0].token,
                        'timestamp': tokenTime,
                    }

                    return result.results[0].token
                }
            }

            return undefined
        }

        this.sessionBySessionID = async (sessionId) => {
            const timestamp = util.getTimestamp()

            if (sessionId && cachedMCPSession[sessionId]) {
                const session = cachedMCPSession[sessionId]
                if (session.last_seen > timestamp - 3600 && session.created_at > timestamp - 86400) {
                    return session
                } else {
                    delete cachedMCPSession[sessionId]
                }
            }

            if (!sessionId) { return undefined }

            const query = 'SELECT `id`, `device_key`, `initialized`, `created_at`, `last_seen` FROM `sessions` WHERE `id` = ? AND `last_seen` > ? AND `created_at` > ?'
            const result = await db.prepare(query).bind(sessionId, timestamp - 3600, timestamp - 86400).run()

            if (result.results.length > 0) {
                cachedMCPSession[sessionId] = result.results[0]

                return result.results[0]
            }

            return undefined
        }

        this.saveSessionBySessionID = async (sessionId, deviceKey, initialized, lastSeen) => {
            const timestamp = util.getTimestamp()
            const query = 'INSERT INTO `sessions` (`id`, `device_key`, `initialized`, `created_at`, `last_seen`) VALUES (?, ?, ?, ?, ?) ON CONFLICT(`id`) DO UPDATE SET `initialized` = EXCLUDED.`initialized`, `last_seen` = EXCLUDED.`last_seen`'
            const result = await db.prepare(query).bind(sessionId, deviceKey || null, initialized ? 1 : 0, timestamp, lastSeen ?? timestamp).run()

            if (cachedMCPSession[sessionId]) {
                cachedMCPSession[sessionId].initialized = initialized ? 1 : 0
                cachedMCPSession[sessionId].last_seen = lastSeen ?? timestamp
            } else {
                cachedMCPSession[sessionId] = {
                    'id': sessionId,
                    'device_key': deviceKey || null,
                    'initialized': initialized ? 1 : 0,
                    'created_at': timestamp,
                    'last_seen': lastSeen ?? timestamp,
                }
            }

            return result
        }

        this.deleteSessionBySessionID = async (sessionId) => {
            const query = 'DELETE FROM `sessions` WHERE `id` = ?'
            const result = await db.prepare(query).bind(sessionId).run()

            delete cachedMCPSession[sessionId]

            return result
        }

        this.cleanupExpiredSessions = async () => {
            const timestamp = util.getTimestamp()

            const query = 'DELETE FROM `sessions` WHERE `last_seen` < ? OR `created_at` < ?'
            const result = await db.prepare(query).bind(timestamp - 3600, timestamp - 86400).run()

            for (const id in cachedMCPSession) {
                const session = cachedMCPSession[id]
                if (session.last_seen < timestamp - 3600 || session.created_at < timestamp - 86400) {
                    delete cachedMCPSession[id]
                }
            }

            return result
        }
    }
}

class Util {
    constructor() {
        this.getTimestamp = () => {
            return Math.floor(Date.now() / 1000)
        }

        this.base64ToArrayBuffer = (base64) => {
            const binaryString = atob(base64)
            const length = binaryString.length
            const buffer = new Uint8Array(length)
            for (let i = 0; i < length; i++) {
                buffer[i] = binaryString.charCodeAt(i)
            }
            return buffer
        }

        this.newShortUUID = async () => {
            const uuid = crypto.randomUUID()
            const hashBuffer = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(uuid))
            const hashArray = Array.from(new Uint8Array(hashBuffer))

            return btoa(String.fromCharCode(...hashArray)).replace(/[^a-zA-Z0-9]|[lIO01]/g, '').slice(0, 22)
        }

        this.newMCPSessionUUID = async () => {
            const uuid = crypto.randomUUID()
            
            return `mcp-session-${uuid}`
        }

        const constantTimeCompare = (a, b) => {
            if (typeof a !== 'string' || typeof b !== 'string') { return false }
            if (a.length !== b.length) { return false }
            let result = 0
            for (let i = 0; i < a.length; i++) {
                result |= a.charCodeAt(i) ^ b.charCodeAt(i)
            }
            return result === 0
        }

        this.validateBasicAuth = (request, basicAuth) => {
            if (basicAuth) {
                const authHeader = request.headers.get('Authorization')
                if (typeof authHeader !== 'string' || !authHeader.startsWith('Basic ')) { return false }
                const received = authHeader.slice(6) // Remove 'Basic ' prefix
                const expected = btoa(`${basicAuth}`)
                return constantTimeCompare(received, expected)
            }
            return true
        }
    }
}

const util = new Util()


// ---------------------------------------------------------------------------------------------
// VadoGram: Telegram web push → Bark
// ---------------------------------------------------------------------------------------------

const VG_ENCODER = new TextEncoder()

async function vadoGramRoute(request, pathname, searchParams, handler, ctx, env) {
    // VGram: messages that were deleted while the app was closed. The app sends its Bark key and gets
    // back the encrypted copies; only the app can open them (the key comes from its web push secret).
    if (request.method === 'POST' && pathname === '/vadogram-deleted') {
        const body = await request.json().catch(() => null)
        if (!body || typeof body.barkKey !== 'string' || !env || !env.database) {
            return new Response('bad request\n', { status: 400 })
        }
        const entries = await vgCollectDeleted(env.database, body.barkKey, Array.isArray(body.ack) ? body.ack : []).catch(() => [])
        return new Response(JSON.stringify(entries), { headers: { 'content-type': 'application/json' } })
    }
    // Open /vadogram-test/<Bark key> in a browser to get a test notification.
    if (request.method === 'GET' && pathname.startsWith('/vadogram-test/')) {
        const key = decodeURIComponent(pathname.slice('/vadogram-test/'.length)).replace(/\/+$/, '')
        const ok = await vgDeliver(handler, { device_key: key, title: 'VadoGram', body: 'Уведомления работают ✅', group: 'VadoGram' }).catch(() => false)
        return new Response(ok ? 'Отправлено ✅\n' : 'Не удалось отправить: проверь ключ Bark\n', {
            status: ok ? 200 : 502,
            headers: { 'content-type': 'text/plain; charset=utf-8' },
        })
    }
    if (!pathname.startsWith('/vadogram/')) {
        return null
    }
    if (request.method !== 'POST') {
        return new Response('VadoGram push relay\n')
    }
    try {
        const route = vgParseRoute(pathname.slice('/vadogram/'.length))
        const body = new Uint8Array(await request.arrayBuffer())
        const encoding = (request.headers.get('content-encoding') || 'aes128gcm').toLowerCase()
        const plain = encoding === 'aesgcm' ? await vgDecryptAesgcm(body, request.headers, route) : await vgDecryptAes128gcm(body, route)
        const data = JSON.parse(new TextDecoder().decode(plain))
        const hideText = searchParams.get('h') === '1'
        // VGram: keep an encrypted copy of each message for two days, so one deleted while the app is
        // closed can still go into the "Deleted and edited" bin; a deletion push marks it.
        if (env && env.database && !hideText) {
            const deleted = vgDeletedIds(data)
            const stash = deleted ? vgMarkDeleted(env.database, route, deleted) : vgStashMessage(env.database, route, data)
            ctx.waitUntil(stash.catch(() => console.log('stash failed')))
        }
        const notification = vgDescribe(data, hideText)
        if (notification) {
            const payload = { device_key: route.barkKey, title: notification.title, body: notification.text, group: notification.group, id: notification.id, url: 'vadogram://' }
            const work = vgDeliver(handler, payload).catch(() => console.log('push not delivered'))
            ctx.waitUntil(work)
        }
    } catch (error) {
        // Nothing about the message is logged.
        console.log('push not decrypted')
    }
    // Always accepted: an error status could make Telegram drop the subscription.
    return new Response(null, { status: 201 })
}

// A Bark key registered on this server gets the push straight from Apple. Any other key belongs
// to the public Bark server (the Bark app's default), so the push is handed to it.
async function vgDeliver(handler, payload) {
    const response = await handler.push(payload)
    if (response.ok) {
        return true
    }
    const fallback = await fetch('https://api.day.app/push', {
        method: 'POST',
        headers: { 'content-type': 'application/json; charset=utf-8' },
        body: JSON.stringify(payload),
    })
    if (!fallback.ok) {
        console.log('push refused: ' + fallback.status)
    }
    return fallback.ok
}

// Subscription token (base64url): private key d (32) | public key (65) | auth (16) | Bark key.
function vgParseRoute(token) {
    const blob = vgBase64urlDecode(token)
    if (blob.length < 114 || blob[32] !== 4) {
        throw new Error('short subscription')
    }
    return {
        d: blob.slice(0, 32),
        publicKey: blob.slice(32, 97),
        auth: blob.slice(97, 113),
        barkKey: new TextDecoder().decode(blob.slice(113)),
    }
}

const VG_MEDIA = {
    PHOTO: '📷 Фото', PHOTOS: '📷 Фото', VIDEO: '📹 Видео', VIDEOS: '📹 Видео', ROUND: '📹 Видеосообщение',
    AUDIO: '🎤 Голосовое сообщение', DOC: '📎 Файл', DOCS: '📎 Файлы', PLAYLIST: '🎵 Музыка', GIF: 'GIF', STICKER: 'Стикер',
    CONTACT: '👤 Контакт', GEO: '📍 Геопозиция', GEOLIVE: '📍 Трансляция геопозиции', POLL: '📊 Опрос', QUIZ: '📊 Викторина',
    GAME: '🎮 Игра', INVOICE: 'Счёт', FWDS: 'Пересланные сообщения', MESSAGES: 'Альбом', NOTEXT: 'Сообщение',
}
// Sync pushes about reads or deletions on other devices; they are not notifications.
const VG_SILENT = /^(READ_|MESSAGE_DELETED|MESSAGE_MUTED|SESSION_REVOKE|GEO_LIVE_PENDING)/

function vgChat(custom, name) {
    if (!custom || typeof custom !== 'object') {
        return {}
    }
    for (const [field, value] of [['channel', custom.channel_id], ['chat', custom.chat_id], ['user', custom.from_id]]) {
        if (value !== undefined && /^\d+$/.test(String(value))) {
            const result = { group: (name || '').trim() || field + value }
            if (custom.msg_id !== undefined && /^\d+$/.test(String(custom.msg_id))) {
                result.id = field + value + 'm' + custom.msg_id
            }
            return result
        }
    }
    return {}
}

// Title and text of a notification, or null for a push that shows nothing.
function vgDescribe(data, hideText) {
    const args = Array.isArray(data.loc_args) ? data.loc_args.map(String) : []
    const key = typeof data.loc_key === 'string' ? data.loc_key : null
    if (key !== null && (key === '' || VG_SILENT.test(key))) {
        return null
    }
    if (data.custom && typeof data.custom === 'object' && String(data.custom.schedule) === '1') {
        return null
    }
    if (key !== null) {
        let title = args[0], author = null, rest = args.slice(1)
        if (key.startsWith('CHAT_')) {
            author = args[0]
            title = args[1]
            rest = args.slice(2)
        }
        const kind = key.replace(/^(CHAT_|CHANNEL_)?(PINNED_)?MESSAGES?_/, '').replace(/^(CHAT_|CHANNEL_)?MESSAGES$/, 'MESSAGES')
        let text
        if (kind === 'TEXT') {
            text = rest.join(' ')
        } else if (kind === 'STICKER') {
            text = [rest[0], VG_MEDIA.STICKER].filter(Boolean).join(' ')
        } else if (kind === 'POLL' || kind === 'QUIZ') {
            text = [VG_MEDIA[kind], rest[0]].filter(Boolean).join(': ')
        } else if (VG_MEDIA[kind]) {
            text = VG_MEDIA[kind]
        } else {
            text = rest.join(' ')
        }
        text = text || 'Новое сообщение'
        if (key.startsWith('PHONE_CALL_REQUEST')) {
            text = '📞 Входящий звонок'
        }
        if (key.startsWith('PINNED_') || key.includes('_PINNED_')) {
            text = '📌 ' + text
        }
        const name = title || 'VadoGram'
        const chat = vgChat(data.custom, name)
        if (hideText) {
            return { title: 'VadoGram', text: 'Новое сообщение', id: chat.id, group: 'VadoGram' }
        }
        return { title: name, text: author ? author + ': ' + text : text, ...chat }
    }
    if (hideText) {
        return { title: 'VadoGram', text: 'Новое сообщение', group: 'VadoGram' }
    }
    const alert = data.aps && typeof data.aps.alert === 'object' ? data.aps.alert : {}
    return { title: String(data.title || alert.title || 'VadoGram'), text: String(data.description || data.body || alert.body || 'Новое сообщение') }
}

async function vgDecryptAes128gcm(body, route) {
    const salt = body.slice(0, 16)
    const recordSize = new DataView(body.buffer, body.byteOffset + 16, 4).getUint32(0)
    const idLength = body[20]
    const senderKey = body.slice(21, 21 + idLength)
    const ciphertext = body.slice(21 + idLength)
    const ecdh = await vgSharedSecret(route, senderKey)
    const ikm = await vgHkdfExpand(await vgHmac(route.auth, ecdh), vgConcat(VG_ENCODER.encode('WebPush: info\0'), route.publicKey, senderKey), 32)
    const prk = await vgHmac(salt, ikm)
    const key = await vgHkdfExpand(prk, VG_ENCODER.encode('Content-Encoding: aes128gcm\0'), 16)
    const nonce = await vgHkdfExpand(prk, VG_ENCODER.encode('Content-Encoding: nonce\0'), 12)
    const chunks = []
    for (let offset = 0, sequence = 0; offset < ciphertext.length; offset += recordSize, sequence++) {
        const record = await vgAesGcmDecrypt(key, vgRecordNonce(nonce, sequence), ciphertext.slice(offset, offset + recordSize))
        let end = record.length - 1
        while (end >= 0 && record[end] === 0) {
            end--
        }
        chunks.push(record.slice(0, Math.max(end, 0)))
    }
    return vgConcat(...chunks)
}

async function vgDecryptAesgcm(body, headers, route) {
    const salt = vgBase64urlDecode(vgHeaderParameter(headers.get('encryption'), 'salt'))
    const senderKey = vgBase64urlDecode(vgHeaderParameter(headers.get('crypto-key'), 'dh'))
    const ecdh = await vgSharedSecret(route, senderKey)
    const prk = await vgHkdfExpand(await vgHmac(route.auth, ecdh), VG_ENCODER.encode('Content-Encoding: auth\0'), 32)
    const context = vgConcat(VG_ENCODER.encode('P-256\0'), vgUint16(route.publicKey.length), route.publicKey, vgUint16(senderKey.length), senderKey)
    const saltedPrk = await vgHmac(salt, prk)
    const key = await vgHkdfExpand(saltedPrk, vgConcat(VG_ENCODER.encode('Content-Encoding: aesgcm\0'), context), 16)
    const nonce = await vgHkdfExpand(saltedPrk, vgConcat(VG_ENCODER.encode('Content-Encoding: nonce\0'), context), 12)
    const record = await vgAesGcmDecrypt(key, nonce, body)
    const padding = (record[0] << 8) | record[1]
    return record.slice(2 + padding)
}

async function vgSharedSecret(route, senderKey) {
    const jwk = {
        kty: 'EC', crv: 'P-256', ext: true,
        d: vgBase64urlEncode(route.d),
        x: vgBase64urlEncode(route.publicKey.slice(1, 33)),
        y: vgBase64urlEncode(route.publicKey.slice(33, 65)),
    }
    const privateKey = await crypto.subtle.importKey('jwk', jwk, { name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits'])
    const publicKey = await crypto.subtle.importKey('raw', senderKey, { name: 'ECDH', namedCurve: 'P-256' }, false, [])
    return new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: publicKey }, privateKey, 256))
}

async function vgHmac(key, data) {
    const hmacKey = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'])
    return new Uint8Array(await crypto.subtle.sign('HMAC', hmacKey, data))
}

async function vgHkdfExpand(prk, info, length) {
    return (await vgHmac(prk, vgConcat(info, new Uint8Array([1])))).slice(0, length)
}

async function vgAesGcmDecrypt(key, nonce, data) {
    const aesKey = await crypto.subtle.importKey('raw', key, { name: 'AES-GCM' }, false, ['decrypt'])
    return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: nonce }, aesKey, data))
}

function vgRecordNonce(nonce, sequence) {
    const result = nonce.slice()
    for (let i = 0; i < 6; i++) {
        result[11 - i] ^= Math.floor(sequence / 2 ** (8 * i)) & 0xff
    }
    return result
}

function vgHeaderParameter(header, name) {
    for (const part of (header || '').split(/[;,]/)) {
        const [key, value] = part.trim().split('=')
        if (key === name && value) {
            return value.replace(/"/g, '')
        }
    }
    throw new Error('missing ' + name)
}

function vgUint16(value) {
    return new Uint8Array([value >> 8, value & 0xff])
}

function vgConcat(...parts) {
    const result = new Uint8Array(parts.reduce((sum, part) => sum + part.length, 0))
    let offset = 0
    for (const part of parts) {
        result.set(part, offset)
        offset += part.length
    }
    return result
}

function vgBase64urlDecode(text) {
    const base64 = text.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(text.length / 4) * 4, '=')
    return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0))
}

function vgBase64urlEncode(bytes) {
    return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}


// ---------------------------------------------------------------------------------------------
// VGram: copies of messages for the "Deleted and edited" bin (D1 table vg_stash)
// ---------------------------------------------------------------------------------------------

const VG_STASH_TTL = 2 * 24 * 60 * 60
const VG_DELETED_TTL = 14 * 24 * 60 * 60
let vgTableReady = false

async function vgTable(database) {
    if (!vgTableReady) {
        await database.prepare('CREATE TABLE IF NOT EXISTS vg_stash (id TEXT NOT NULL, owner TEXT NOT NULL, iv TEXT NOT NULL, data TEXT NOT NULL, t INTEGER NOT NULL, deleted_at INTEGER, PRIMARY KEY (owner, id))').run()
        vgTableReady = true
    }
}

async function vgOwner(barkKey) {
    return vgBase64urlEncode(new Uint8Array(await crypto.subtle.digest('SHA-256', VG_ENCODER.encode('vgram-owner|' + barkKey))))
}

async function vgStashKey(auth) {
    const digest = await crypto.subtle.digest('SHA-256', vgConcat(VG_ENCODER.encode('vgram-stash|'), auth))
    return crypto.subtle.importKey('raw', digest, 'AES-GCM', false, ['encrypt'])
}

function vgChatKey(custom) {
    if (!custom || typeof custom !== 'object') {
        return null
    }
    for (const [field, value] of [['channel', custom.channel_id], ['chat', custom.chat_id], ['user', custom.from_id]]) {
        if (value !== undefined && /^\d+$/.test(String(value))) {
            return field + String(value)
        }
    }
    return null
}

// The message ids a MESSAGE_DELETED push names, with its chat, or null for any other push.
function vgDeletedIds(data) {
    const key = typeof data.loc_key === 'string' ? data.loc_key : ''
    const chat = vgChatKey(data.custom)
    if (!chat || !key.startsWith('MESSAGE_DELETED') || data.custom.messages === undefined) {
        return null
    }
    const ids = String(data.custom.messages).split(',').map((value) => value.trim()).filter((value) => /^\d+$/.test(value))
    return ids.length ? { chat, ids } : null
}

async function vgStashMessage(database, route, data) {
    const key = typeof data.loc_key === 'string' ? data.loc_key : ''
    const custom = data.custom && typeof data.custom === 'object' ? data.custom : null
    const chat = vgChatKey(custom)
    if (!chat || !key || key.includes('PINNED') || key.startsWith('PHONE_CALL') || VG_SILENT.test(key) || !/^\d+$/.test(String(custom.msg_id))) {
        return
    }
    const notification = vgDescribe(data, false)
    if (!notification) {
        return
    }
    const args = Array.isArray(data.loc_args) ? data.loc_args.map(String) : []
    let text = notification.text
    if (key.startsWith('CHAT_') && args[0] && text.startsWith(args[0] + ': ')) {
        text = text.slice(args[0].length + 2)
    }
    const from = /^\d+$/.test(String(custom.from_id)) ? String(custom.from_id) : null
    const now = Math.floor(Date.now() / 1000)
    const record = { chat, msg: Number(custom.msg_id), from, text: text.slice(0, 4096), date: now }
    const iv = crypto.getRandomValues(new Uint8Array(12))
    const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await vgStashKey(route.auth), VG_ENCODER.encode(JSON.stringify(record))))
    await vgTable(database)
    await database.prepare('INSERT OR REPLACE INTO vg_stash (id, owner, iv, data, t, deleted_at) VALUES (?, ?, ?, ?, ?, NULL)')
        .bind(chat + 'm' + custom.msg_id, await vgOwner(route.barkKey), vgBase64urlEncode(iv), vgBase64urlEncode(sealed), now).run()
    if (Math.random() < 0.05) {
        await vgPurge(database, now)
    }
}

async function vgMarkDeleted(database, route, deleted) {
    await vgTable(database)
    const owner = await vgOwner(route.barkKey)
    const now = Math.floor(Date.now() / 1000)
    for (const id of deleted.ids.slice(0, 500)) {
        await database.prepare('UPDATE vg_stash SET deleted_at = ? WHERE owner = ? AND id = ? AND deleted_at IS NULL').bind(now, owner, deleted.chat + 'm' + id).run()
    }
}

async function vgPurge(database, now) {
    await database.prepare('DELETE FROM vg_stash WHERE (deleted_at IS NULL AND t < ?) OR (deleted_at IS NOT NULL AND deleted_at < ?)').bind(now - VG_STASH_TTL, now - VG_DELETED_TTL).run()
}

async function vgCollectDeleted(database, barkKey, ack) {
    await vgTable(database)
    const owner = await vgOwner(barkKey)
    for (const id of ack.filter((value) => typeof value === 'string').slice(0, 1000)) {
        await database.prepare('DELETE FROM vg_stash WHERE owner = ? AND id = ?').bind(owner, id).run()
    }
    await vgPurge(database, Math.floor(Date.now() / 1000))
    const result = await database.prepare('SELECT id, iv, data, deleted_at FROM vg_stash WHERE owner = ? AND deleted_at IS NOT NULL LIMIT 300').bind(owner).all()
    return (result.results || []).map((row) => ({ id: row.id, iv: row.iv, data: row.data, deletedAt: row.deleted_at }))
}
