#!/usr/bin/env python3
"""Strict validation of owner's exact profile and already-installed key."""
import datetime, hashlib, pathlib, plistlib, re, subprocess, sys
TEAM = 'D2VU5V6WFF'
BUNDLE = 'cc.chaihome.nothing'
UUID = '67a7e76f-7c02-42c8-acf2-af5c2e2e2d08'
CERT_SHA256 = 'da8d8afa8ddd17936cca66d1eb01ee16332948da9e558fbea68ebbe3f5550f1a'
CERT_SHA1 = '08F7DECA7E5E3E74308F91E62B98571B1F0F5E51'
def require(condition, code):
    if not condition: raise ValueError(code)
def run(args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, **kwargs).stdout
def validate(path, keychain):
    p=plistlib.loads(run(['security','cms','-D','-i',str(path)]))
    e=p.get('Entitlements',{})
    require(p.get('Name')=='ChaiNothing AppStore' and str(p.get('UUID','')).lower()==UUID,'PROFILE_ID')
    require(p.get('TeamIdentifier')==[TEAM] and e.get('application-identifier')==TEAM+'.'+BUNDLE and e.get('com.apple.developer.team-identifier')==TEAM,'TEAM_BUNDLE')
    require(p.get('CreationDate')<=datetime.datetime.utcnow()<p.get('ExpirationDate'),'PROFILE_DATE')
    require(not p.get('ProvisionedDevices') and not p.get('ProvisionsAllDevices') and e.get('get-task-allow') is False and e.get('beta-reports-active') is True,'APPSTORE_PROFILE')
    require(e.get('com.apple.developer.game-center') is True,'GAME_CENTER')
    attest=e.get('com.apple.developer.devicecheck.appattest-environment')
    require(attest=='production' or isinstance(attest,list) and 'production' in attest,'APP_ATTEST')
    certs=p.get('DeveloperCertificates',[])
    require(len(certs)==1 and hashlib.sha256(certs[0]).hexdigest()==CERT_SHA256,'PROFILE_CERTIFICATE')
    identities=run(['security','find-identity','-v','-p','codesigning',str(keychain)]).decode()
    require(any(CERT_SHA1 in line and 'Apple Distribution:' in line for line in identities.splitlines()),'PRIVATE_KEY_PAIR_NOT_FOUND')
    print('Profile UUID, team, bundle, dates, App Store capabilities and exact distribution identity verified')
def main():
    try: validate(pathlib.Path(sys.argv[1]),pathlib.Path(sys.argv[2]))
    except ValueError as e:
        print('Signing validation failed: '+str(e),file=sys.stderr);return 1
    except Exception:
        print('Signing validation failed; details suppressed',file=sys.stderr);return 1
    return 0
if __name__=='__main__': sys.exit(main())
