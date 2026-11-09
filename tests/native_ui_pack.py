"""Read the UI.pack shipped with this B42 installation for offline asset QA."""
import struct

def pages(path):
    with path.open('rb') as f:
        def integer():return struct.unpack('<i',f.read(4))[0]
        def string():return f.read(integer()).decode('utf8')
        header=f.read(4)
        packed=header==b'PZPK'
        if packed:
            version=integer()
            if version!=1: raise ValueError(f'unsupported texture-pack version: {version}')
            count_pages=integer()
        else:
            f.seek(0);count_pages=integer()
        for _ in range(count_pages):
            name=string();count=integer();integer();regions=[]
            for _ in range(count):regions.append((string(),struct.unpack('<8i',f.read(32))))
            if packed:
                size=integer();png=f.read(size)
                if len(png)!=size: raise EOFError('truncated texture-pack page')
                yield name,regions,png
                continue
            start=f.tell();assert f.read(8)==b'\x89PNG\r\n\x1a\n'
            while True:
                size=struct.unpack('>I',f.read(4))[0];kind=f.read(4);f.seek(size+4,1)
                if kind==b'IEND':break
            end=f.tell();f.seek(start);png=f.read(end-start)
            assert f.read(4)==b'\xef\xbe\xad\xde'
            yield name,regions,png
