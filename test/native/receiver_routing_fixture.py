"""One TX-8270 with two independent volume registers. Only main-zone eISCP changes TV volume."""
import http.server
import os
import socketserver
import struct
import subprocess
import threading
import time
import xml.etree.ElementTree as ET

from iscp_fixture import frame

# Model, main zone and selectors excerpted from the published TX-8270 NRI response.
# The MAC, renderer UDN, input transitions and volume registers are simulated.
# https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation/TX-8270.xml
NRI = ('<response status="ok"><device><brand>ONKYO</brand><model>TX-8270</model>'
       '<macaddress>020000000052</macaddress><zonelist><zone id="1" value="1" volmax="82"/>'
       '<zone id="2" value="1" volmax="0"/></zonelist><selectorlist>'
       '<selector id="20" value="1" name="TV/TAPE" zone="03"/>'
       '<selector id="2b" value="1" name="NET" zone="03"/></selectorlist></device></response>')


class MainZone(socketserver.StreamRequestHandler):
    def handle(self):
        while header := self.rfile.read(16):
            if self.server.offline:
                return
            magic, size, length, version = struct.unpack('>4sIIB3x', header)
            assert (magic, size, version) == (b'ISCP', 16, 1)
            raw = self.rfile.read(length)
            assert raw.startswith(b'!1') and raw.endswith(b'\r')
            command = raw[2:-1].decode()
            if command in ('MVLUP', 'MVLDOWN'):
                self.server.main_level += 1 if command == 'MVLUP' else -1
                mode = self.server.mode
                self.server.adjustments.append((self.server.source, mode, command))
                response = 'MVL%02X' % self.server.main_level
                if mode == 'no-reply':
                    # The receiver applied the press. Keep the socket open through the client's deadline.
                    continue
                if mode == 'fragmented':
                    wire = frame(response.encode())
                    time.sleep(0.15)
                    self.wfile.write(wire[:7])
                    time.sleep(0.05)
                    self.wfile.write(wire[7:])
                    continue
            elif command.startswith('SLI'):
                self.server.source = command[3:]
                response = command
            else:
                response = {'NRIQSTN': 'NRI' + NRI.replace('TX-8270', self.server.model), 'PWRQSTN': 'PWR01', 'AMTQSTN': 'AMT00',
                            'MVLQSTN': 'MVL%02X' % self.server.main_level}[command]
            self.wfile.write(frame(response.encode()))


class Renderer(http.server.BaseHTTPRequestHandler):
    service = 'urn:schemas-upnp-org:service:RenderingControl:1'

    def reply(self, text):
        data = text.encode()
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        s = self.server
        if self.path == '/device.xml':
            self.reply(f'<root><device><deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>'
                       f'<manufacturer>Onkyo Corporation</manufacturer><modelName>{s.renderer_model}</modelName><UDN>uuid:{s.uid}</UDN>'
                       f'<serviceList><service><serviceType>{self.service}</serviceType><controlURL>/render</controlURL>'
                       '<SCPDURL>/service.xml</SCPDURL></service></serviceList></device></root>')
        elif self.path == '/service.xml':
            self.reply('<scpd><actionList><action><name>GetVolume</name></action><action><name>SetVolume</name></action>'
                       '</actionList><serviceStateTable><stateVariable><name>Volume</name><allowedValueRange>'
                       '<minimum>0</minimum><maximum>100</maximum></allowedValueRange></stateVariable></serviceStateTable></scpd>')
        elif self.path == '/levels':
            self.reply(f'{s.amp.main_level},{s.renderer_level}')
        elif self.path.startswith('/mode/'):
            mode = self.path.removeprefix('/mode/')
            assert mode in ('normal', 'fragmented', 'no-reply', 'recovery')
            s.amp.mode = mode
            self.reply('')
        elif self.path == '/unlisted-renderer':
            s.renderer_model = 'Separate Player'
            self.reply('')
        elif self.path == '/native-offline':
            s.renderer_model = 'TX-8270'
            s.amp.offline = True
            self.reply('')
        elif self.path == '/native-mismatch':
            s.amp.model = 'TX-NR646'
            self.reply('')
        elif self.path == '/replace-renderer':
            s.amp.model = 'TX-8270'
            s.uid = 'replacement'
            self.reply('')
        else:
            self.send_error(404)

    def do_POST(self):
        action = self.headers['SOAPAction'].strip('"').split('#')[1]
        body = ET.fromstring(self.rfile.read(int(self.headers['Content-Length'])))
        if action == 'SetVolume':
            self.server.renderer_level = int(body.findtext('.//DesiredVolume'))
            self.server.renderer_writes.append(self.server.renderer_level)
        fields = f'<CurrentVolume>{self.server.renderer_level}</CurrentVolume>' if action == 'GetVolume' else ''
        self.reply('<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                   f'<u:{action}Response xmlns:u="{self.service}">{fields}</u:{action}Response></s:Body></s:Envelope>')

    def log_message(self, *_):
        pass


def verify(binary, host):
    with socketserver.ThreadingTCPServer((host, 0), MainZone) as amp, \
            http.server.ThreadingHTTPServer((host, 0), Renderer) as web:
        amp.daemon_threads = True
        amp.main_level, amp.source, amp.adjustments, amp.offline, amp.model = 20, '20', [], False, 'TX-8270'
        amp.mode = 'normal'
        web.amp, web.renderer_level, web.uid, web.renderer_model = amp, 60, 'original', 'TX-8270'
        web.renderer_writes = []
        for service in (amp, web):
            threading.Thread(target=service.serve_forever, daemon=True).start()
        try:
            subprocess.run([str(binary), '--receiver-routing', f'http://{host}:{web.server_port}/device.xml'],
                           env=dict(os.environ, OTOHA_FIXTURE_ISCP_PORT=str(amp.server_address[1])), check=True, timeout=30)
            expected = [('20', 'normal', 'MVLUP'), ('20', 'normal', 'MVLDOWN')]
            expected.extend((source, mode, command)
                            for source in ('20', '2B')
                            for mode in ('normal', 'fragmented', 'no-reply', 'recovery')
                            for command in ('MVLUP', 'MVLDOWN'))
            expected.append(('20', 'recovery', 'MVLUP'))
            assert amp.adjustments == expected, (expected, amp.adjustments)
            assert not web.renderer_writes, web.renderer_writes
        finally:
            amp.shutdown()
            web.shutdown()
    print('Verified 16 TX-8270 volume presses from the app and Control Center on TV and NET. '
          'Four unconfirmed writes applied once, the next presses succeeded, and the renderer received zero writes.')
