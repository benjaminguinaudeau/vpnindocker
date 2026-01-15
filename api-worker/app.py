"""
API Worker for VPN Proxy Requests

This Flask application runs inside a VPN container and routes HTTP requests
through Mullvad SOCKS5 proxies that are only accessible within the VPN tunnel.
Supports JavaScript rendering via Playwright for sites that require JS execution.
"""

from flask import Flask, request, jsonify
import requests
import os
import traceback

app = Flask(__name__)

# Playwright imports (lazy loaded to avoid startup overhead)
_playwright = None
_browser = None

# Default timeout for proxied requests
DEFAULT_TIMEOUT = 60


@app.route('/health', methods=['GET'])
def health():
    """Health check endpoint that also returns VPN exit IP."""
    try:
        # Get current VPN exit IP
        resp = requests.get('https://api.ipify.org', timeout=10)
        vpn_ip = resp.text.strip()

        # Check Mullvad connection
        mullvad_resp = requests.get('https://am.i.mullvad.net/connected', timeout=10)
        mullvad_status = mullvad_resp.text.strip()

        return jsonify({
            'status': 'ok',
            'vpn_ip': vpn_ip,
            'mullvad': mullvad_status
        })
    except Exception as e:
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500


@app.route('/request', methods=['POST'])
def proxy_request():
    """
    Execute an HTTP request through a specified SOCKS5 proxy.

    Request body:
    {
        "url": "https://example.com",
        "method": "GET",  # optional, default GET
        "proxy": "us-nyc-wg-socks5-001.relays.mullvad.net:1080",  # optional
        "headers": {},  # optional
        "body": null,  # optional, for POST/PUT
        "timeout": 60  # optional
    }

    Response:
    {
        "status": 200,
        "body": "...",
        "headers": {...},
        "proxy_used": "..."
    }
    """
    try:
        data = request.json

        if not data or 'url' not in data:
            return jsonify({'error': 'Missing required field: url'}), 400

        url = data['url']
        method = data.get('method', 'GET').upper()
        proxy = data.get('proxy')
        headers = data.get('headers', {})
        body = data.get('body')
        timeout = data.get('timeout', DEFAULT_TIMEOUT)

        # Configure SOCKS5 proxy if specified
        proxies = None
        if proxy:
            # Handle proxy format (with or without port)
            if ':' not in proxy:
                proxy = f"{proxy}:1080"
            proxies = {
                'http': f'socks5h://{proxy}',
                'https': f'socks5h://{proxy}'
            }

        # Execute the request
        resp = requests.request(
            method=method,
            url=url,
            headers=headers,
            json=body if body and method in ['POST', 'PUT', 'PATCH'] else None,
            data=body if body and method not in ['POST', 'PUT', 'PATCH'] else None,
            proxies=proxies,
            timeout=timeout,
            allow_redirects=True
        )

        return jsonify({
            'status': resp.status_code,
            'body': resp.text,
            'headers': dict(resp.headers),
            'proxy_used': proxy
        })

    except requests.exceptions.Timeout:
        return jsonify({
            'error': 'Request timed out',
            'proxy_used': data.get('proxy')
        }), 504

    except requests.exceptions.ProxyError as e:
        return jsonify({
            'error': f'Proxy error: {str(e)}',
            'proxy_used': data.get('proxy')
        }), 502

    except Exception as e:
        return jsonify({
            'error': str(e),
            'traceback': traceback.format_exc()
        }), 500


@app.route('/batch', methods=['POST'])
def batch_request():
    """
    Execute multiple requests in sequence.

    Request body:
    {
        "requests": [
            {"url": "...", "proxy": "...", ...},
            {"url": "...", "proxy": "...", ...}
        ]
    }

    Response:
    {
        "results": [
            {"status": 200, "body": "...", ...},
            {"status": 200, "body": "...", ...}
        ]
    }
    """
    try:
        data = request.json

        if not data or 'requests' not in data:
            return jsonify({'error': 'Missing required field: requests'}), 400

        results = []
        for req in data['requests']:
            # Use internal proxy_request logic
            with app.test_request_context(
                '/request',
                method='POST',
                json=req,
                content_type='application/json'
            ):
                response = proxy_request()
                if isinstance(response, tuple):
                    result = response[0].get_json()
                else:
                    result = response.get_json()
                results.append(result)

        return jsonify({'results': results})

    except Exception as e:
        return jsonify({
            'error': str(e),
            'traceback': traceback.format_exc()
        }), 500


@app.route('/render', methods=['POST'])
def render_page():
    """
    Render a page with JavaScript execution using Playwright/Chromium.

    Request body:
    {
        "url": "https://www.google.com/search?q=food",
        "proxy": "10.124.1.94:1080",  # optional SOCKS5 proxy
        "timeout": 30000,  # optional, milliseconds
        "wait_selector": ".g",  # optional, wait for CSS selector
        "user_agent": "Mozilla/5.0..."  # optional
    }

    Response:
    {
        "status": 200,
        "body": "<html>...",
        "proxy_used": "10.124.1.94:1080"
    }
    """
    try:
        from playwright.sync_api import sync_playwright

        data = request.json

        if not data or 'url' not in data:
            return jsonify({'error': 'Missing required field: url'}), 400

        url = data['url']
        proxy = data.get('proxy')
        timeout = data.get('timeout', 30000)
        wait_selector = data.get('wait_selector')
        user_agent = data.get('user_agent',
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/121.0.0.0 Safari/537.36')

        # Configure proxy for Playwright
        proxy_config = None
        if proxy:
            if ':' not in proxy:
                proxy = f"{proxy}:1080"
            proxy_config = {'server': f'socks5://{proxy}'}

        with sync_playwright() as p:
            # Launch browser with proxy config and anti-detection settings
            browser = p.chromium.launch(
                headless=True,
                proxy=proxy_config,
                executable_path='/usr/bin/chromium',
                args=[
                    '--no-sandbox',
                    '--disable-setuid-sandbox',
                    '--disable-dev-shm-usage',
                    '--disable-gpu',
                    '--disable-blink-features=AutomationControlled',
                    '--disable-web-security',
                    '--disable-features=IsolateOrigins,site-per-process'
                ]
            )

            # Create context with realistic browser profile
            context = browser.new_context(
                user_agent=user_agent,
                viewport={'width': 1920, 'height': 1080},
                locale='en-US',
                timezone_id='America/New_York',
                geolocation={'longitude': -74.0060, 'latitude': 40.7128},
                permissions=['geolocation'],
                color_scheme='light'
            )

            # Remove webdriver property to avoid detection
            context.add_init_script("""
                Object.defineProperty(navigator, 'webdriver', {
                    get: () => undefined
                });
            """)

            page = context.new_page()
            page.set_default_timeout(timeout)

            # Navigate to URL
            page.goto(url, wait_until='networkidle')

            # Extra wait for dynamic content and any JS challenges
            import time
            time.sleep(3)

            # Wait for specific selector if requested
            if wait_selector:
                try:
                    page.wait_for_selector(wait_selector, timeout=timeout)
                except Exception:
                    pass  # Continue even if selector not found

            # Additional wait for any remaining JS execution
            page.wait_for_load_state('networkidle')

            # Get rendered HTML
            html = page.content()

            # Cleanup
            context.close()
            browser.close()

        return jsonify({
            'status': 200,
            'body': html,
            'proxy_used': proxy
        })

    except Exception as e:
        return jsonify({
            'error': str(e),
            'traceback': traceback.format_exc(),
            'proxy_used': data.get('proxy') if 'data' in dir() else None
        }), 500


if __name__ == '__main__':
    port = int(os.environ.get('PORT', 8080))
    app.run(host='0.0.0.0', port=port, debug=False)
