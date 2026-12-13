import argparse,json,sys
from pathlib import Path
from .importer import ImportFailure,write_package

def main():
    parser=argparse.ArgumentParser(description='Prepare an engine-neutral PalPlayerModels avatar (not a cooked Unreal asset)')
    parser.add_argument('source',type=Path);parser.add_argument('destination',type=Path)
    parser.add_argument('--allow-sharing',action='store_true',help='Record explicit permission to distribute the output model')
    args=parser.parse_args()
    try:result=write_package(args.source,args.destination,allow_sharing=args.allow_sharing)
    except (ImportFailure,OSError) as error:print(f'Import failed: {error}',file=sys.stderr);return 1
    print(json.dumps(result,indent=2));return 0
if __name__=='__main__':raise SystemExit(main())
