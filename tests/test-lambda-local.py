#!/usr/bin/env python3
"""
Local Lambda Function Tester

이 스크립트는 Lambda 함수를 로컬에서 테스트합니다.
실제로 브랜치를 삭제하지 않고 dry-run 모드로 테스트할 수 있습니다.

사용법:
    # Dry-run (브랜치를 삭제하지 않음)
    python test-lambda-local.py --dry-run

    # 실제 삭제 (주의!)
    python test-lambda-local.py --app-id d1a2b3c4d5e6f7 --branches dev,staging
"""

import json
import os
import sys
import argparse
from pathlib import Path

# Lambda 함수 디렉토리를 Python 경로에 추가
lambda_dir = Path(__file__).parent.parent / "lambda"
sys.path.insert(0, str(lambda_dir))

# Lambda 함수 import (환경 변수 설정 후)
def setup_environment(app_id, branches, dry_run=True):
    """테스트 환경 변수 설정"""
    os.environ['AMPLIFY_APP_ID'] = app_id
    os.environ['BRANCH_NAMES'] = json.dumps(branches)

    if dry_run:
        print("🔹 DRY-RUN MODE: 실제로 브랜치를 삭제하지 않습니다")
        os.environ['DRY_RUN'] = 'true'
    else:
        print("⚠️  LIVE MODE: 실제로 브랜치를 삭제합니다!")
        os.environ['DRY_RUN'] = 'false'


def load_test_event(event_file='lambda-test-event.json'):
    """테스트 이벤트 로드"""
    event_path = Path(__file__).parent / event_file

    if not event_path.exists():
        print(f"❌ 테스트 이벤트 파일을 찾을 수 없습니다: {event_path}")
        sys.exit(1)

    with open(event_path, 'r') as f:
        return json.load(f)


def mock_amplify_client():
    """Dry-run 모드를 위한 Mock Amplify 클라이언트"""
    import boto3
    from unittest.mock import MagicMock

    if os.environ.get('DRY_RUN') == 'true':
        print("🔧 Amplify 클라이언트를 Mock으로 대체합니다")

        # Mock 클라이언트 생성
        mock_client = MagicMock()

        # get_branch mock
        def mock_get_branch(**kwargs):
            print(f"   [MOCK] get_branch: {kwargs['branchName']}")
            return {
                'branch': {
                    'branchArn': f"arn:aws:amplify:us-east-1:123456789012:apps/{kwargs['appId']}/branches/{kwargs['branchName']}"
                }
            }

        # delete_branch mock
        def mock_delete_branch(**kwargs):
            print(f"   [MOCK] delete_branch: {kwargs['branchName']} (DRY-RUN - 실제 삭제 안 함)")
            return {
                'branch': {
                    'branchArn': f"arn:aws:amplify:us-east-1:123456789012:apps/{kwargs['appId']}/branches/{kwargs['branchName']}"
                }
            }

        mock_client.get_branch = mock_get_branch
        mock_client.delete_branch = mock_delete_branch

        # boto3.client를 mock으로 대체
        original_client = boto3.client
        def mocked_client(service_name, *args, **kwargs):
            if service_name == 'amplify':
                return mock_client
            return original_client(service_name, *args, **kwargs)

        boto3.client = mocked_client


def test_lambda_function(event, context=None):
    """Lambda 함수 테스트 실행"""
    print("\n" + "="*70)
    print("🧪 Lambda 함수 테스트 시작")
    print("="*70 + "\n")

    # 환경 변수 출력
    print("📋 환경 변수:")
    print(f"   AMPLIFY_APP_ID: {os.environ.get('AMPLIFY_APP_ID')}")
    print(f"   BRANCH_NAMES: {os.environ.get('BRANCH_NAMES')}")
    print(f"   DRY_RUN: {os.environ.get('DRY_RUN')}\n")

    # 이벤트 출력
    print("📨 입력 이벤트:")
    sns_message = json.loads(event['Records'][0]['Sns']['Message'])
    print(f"   Alarm Name: {sns_message.get('AlarmName')}")
    print(f"   New State: {sns_message.get('NewStateValue')}")
    print(f"   Reason: {sns_message.get('NewStateReason')}\n")

    # Lambda 함수 import 및 실행
    try:
        import handler

        print("🚀 Lambda 함수 실행 중...\n")
        result = handler.lambda_handler(event, context)

        print("\n" + "="*70)
        print("✅ Lambda 함수 실행 완료")
        print("="*70 + "\n")

        print("📤 응답:")
        print(json.dumps(result, indent=2))

        # 결과 파싱
        if result['statusCode'] == 200:
            body = json.loads(result['body'])
            if 'results' in body:
                print("\n📊 브랜치 삭제 결과:")
                for res in body['results']:
                    status_icon = {
                        'deleted': '✅',
                        'failed': '❌',
                        'skipped': '⏭️'
                    }.get(res['status'], '❓')

                    print(f"   {status_icon} {res['branch_name']}: {res['status']}")
                    if res['status'] == 'failed':
                        print(f"      오류: {res.get('error_message', res.get('error', 'Unknown'))}")

        return result

    except Exception as e:
        print(f"\n❌ 오류 발생: {str(e)}")
        import traceback
        traceback.print_exc()
        sys.exit(1)


def main():
    parser = argparse.ArgumentParser(
        description='Lambda 함수를 로컬에서 테스트합니다.',
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
예시:
  # Dry-run 테스트 (브랜치 삭제하지 않음)
  python test-lambda-local.py --dry-run --app-id d1a2b3c4d5e6f7 --branches dev,staging

  # 실제 삭제 테스트 (주의!)
  python test-lambda-local.py --app-id d1a2b3c4d5e6f7 --branches test-branch

  # 커스텀 이벤트 파일 사용
  python test-lambda-local.py --dry-run --event custom-event.json
        """
    )

    parser.add_argument(
        '--app-id',
        type=str,
        default='d1a2b3c4d5e6f7',
        help='Amplify App ID (기본값: d1a2b3c4d5e6f7)'
    )

    parser.add_argument(
        '--branches',
        type=str,
        default='dev,staging',
        help='삭제할 브랜치 목록 (쉼표로 구분, 기본값: dev,staging)'
    )

    parser.add_argument(
        '--dry-run',
        action='store_true',
        default=True,
        help='Dry-run 모드 (브랜치를 실제로 삭제하지 않음, 기본값)'
    )

    parser.add_argument(
        '--live',
        action='store_true',
        help='실제 삭제 모드 (주의: 실제로 브랜치를 삭제합니다!)'
    )

    parser.add_argument(
        '--event',
        type=str,
        default='lambda-test-event.json',
        help='테스트 이벤트 JSON 파일 경로'
    )

    args = parser.parse_args()

    # Live 모드 확인
    dry_run = not args.live

    if not dry_run:
        print("\n⚠️  경고: LIVE 모드로 실행합니다!")
        print("⚠️  실제로 Amplify 브랜치가 삭제됩니다!")
        response = input("계속하시겠습니까? (yes/no): ")
        if response.lower() != 'yes':
            print("취소되었습니다.")
            sys.exit(0)

    # 브랜치 목록 파싱
    branches = [b.strip() for b in args.branches.split(',')]

    # 환경 설정
    setup_environment(args.app_id, branches, dry_run)

    # Mock 클라이언트 설정 (dry-run 모드)
    if dry_run:
        mock_amplify_client()

    # 테스트 이벤트 로드
    event = load_test_event(args.event)

    # Lambda 함수 테스트
    test_lambda_function(event)


if __name__ == '__main__':
    main()
