import json
import os
import logging
import boto3
from botocore.exceptions import ClientError

# Configure logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Initialize Amplify client
amplify_client = boto3.client('amplify')


def lambda_handler(event, context):
    """
    Lambda function to delete Amplify branches when cost threshold is exceeded.

    This function is triggered by SNS notifications from a CloudWatch billing alarm.
    It deletes specified Amplify branches to stop incurring costs.

    Args:
        event: SNS event containing CloudWatch alarm data
        context: Lambda context object

    Returns:
        dict: Response with status code and results
    """
    logger.info(f"Received event: {json.dumps(event)}")

    try:
        # Parse environment variables
        app_id = os.environ.get('AMPLIFY_APP_ID')
        branch_names_json = os.environ.get('BRANCH_NAMES', '[]')

        if not app_id:
            raise ValueError("AMPLIFY_APP_ID environment variable is required")

        try:
            branch_names = json.loads(branch_names_json)
        except json.JSONDecodeError as e:
            raise ValueError(f"Invalid BRANCH_NAMES JSON format: {e}")

        if not branch_names:
            raise ValueError("At least one branch name must be specified in BRANCH_NAMES")

        logger.info(f"App ID: {app_id}")
        logger.info(f"Branch names to delete: {branch_names}")

        # Parse SNS message
        sns_message = parse_sns_message(event)

        # Check if alarm is in ALARM state
        if not is_alarm_triggered(sns_message):
            logger.info("Alarm is not in ALARM state. No action taken.")
            return {
                'statusCode': 200,
                'body': json.dumps({
                    'message': 'Alarm not in ALARM state',
                    'alarm_state': sns_message.get('NewStateValue', 'UNKNOWN')
                })
            }

        # Log alarm details
        log_alarm_details(sns_message)

        # Delete branches
        results = delete_branches(app_id, branch_names)

        # Prepare response
        response = {
            'statusCode': 200,
            'body': json.dumps({
                'message': 'Branch deletion process completed',
                'app_id': app_id,
                'results': results
            })
        }

        logger.info(f"Response: {json.dumps(response)}")
        return response

    except Exception as e:
        logger.error(f"Error in lambda_handler: {str(e)}", exc_info=True)
        return {
            'statusCode': 500,
            'body': json.dumps({
                'error': str(e),
                'message': 'Failed to process alarm notification'
            })
        }


def parse_sns_message(event):
    """
    Parse SNS message from the event.

    Args:
        event: Lambda event containing SNS records

    Returns:
        dict: Parsed SNS message

    Raises:
        ValueError: If event format is invalid
    """
    try:
        # SNS events contain records
        if 'Records' not in event:
            raise ValueError("No Records found in event")

        # Get first record (should only be one for SNS)
        record = event['Records'][0]

        if 'Sns' not in record:
            raise ValueError("No SNS data found in record")

        # Parse SNS message
        sns_data = record['Sns']
        message_str = sns_data.get('Message', '{}')

        # CloudWatch alarm messages are JSON strings
        message = json.loads(message_str)

        return message

    except (KeyError, IndexError, json.JSONDecodeError) as e:
        raise ValueError(f"Failed to parse SNS message: {e}")


def is_alarm_triggered(sns_message):
    """
    Check if the CloudWatch alarm is in ALARM state.

    Args:
        sns_message: Parsed SNS message containing alarm data

    Returns:
        bool: True if alarm is in ALARM state, False otherwise
    """
    new_state = sns_message.get('NewStateValue', '')
    return new_state == 'ALARM'


def log_alarm_details(sns_message):
    """
    Log details about the CloudWatch alarm.

    Args:
        sns_message: Parsed SNS message containing alarm data
    """
    alarm_name = sns_message.get('AlarmName', 'Unknown')
    alarm_description = sns_message.get('AlarmDescription', 'N/A')
    new_state = sns_message.get('NewStateValue', 'Unknown')
    old_state = sns_message.get('OldStateValue', 'Unknown')
    reason = sns_message.get('NewStateReason', 'N/A')

    logger.info(f"Alarm Name: {alarm_name}")
    logger.info(f"Alarm Description: {alarm_description}")
    logger.info(f"State Change: {old_state} -> {new_state}")
    logger.info(f"Reason: {reason}")

    # Log trigger information
    trigger = sns_message.get('Trigger', {})
    if trigger:
        metric_name = trigger.get('MetricName', 'Unknown')
        namespace = trigger.get('Namespace', 'Unknown')
        threshold = trigger.get('Threshold', 'Unknown')

        logger.info(f"Metric: {namespace}/{metric_name}")
        logger.info(f"Threshold: {threshold}")


def delete_branches(app_id, branch_names):
    """
    Delete specified Amplify branches.

    Args:
        app_id: Amplify app ID
        branch_names: List of branch names to delete

    Returns:
        list: Results for each branch deletion attempt
    """
    results = []

    for branch_name in branch_names:
        try:
            logger.info(f"Attempting to delete branch: {branch_name}")

            # Check if branch exists first
            try:
                amplify_client.get_branch(
                    appId=app_id,
                    branchName=branch_name
                )
                logger.info(f"Branch '{branch_name}' exists, proceeding with deletion")
            except ClientError as e:
                if e.response['Error']['Code'] == 'NotFoundException':
                    logger.warning(f"Branch '{branch_name}' does not exist, skipping")
                    results.append({
                        'branch_name': branch_name,
                        'status': 'skipped',
                        'reason': 'Branch does not exist'
                    })
                    continue
                else:
                    raise

            # Delete the branch
            response = amplify_client.delete_branch(
                appId=app_id,
                branchName=branch_name
            )

            logger.info(f"Successfully deleted branch: {branch_name}")
            logger.debug(f"Delete response: {json.dumps(response, default=str)}")

            results.append({
                'branch_name': branch_name,
                'status': 'deleted',
                'branch_arn': response.get('branch', {}).get('branchArn', 'N/A')
            })

        except ClientError as e:
            error_code = e.response['Error']['Code']
            error_message = e.response['Error']['Message']

            logger.error(f"Failed to delete branch '{branch_name}': {error_code} - {error_message}")

            results.append({
                'branch_name': branch_name,
                'status': 'failed',
                'error_code': error_code,
                'error_message': error_message
            })

        except Exception as e:
            logger.error(f"Unexpected error deleting branch '{branch_name}': {str(e)}", exc_info=True)

            results.append({
                'branch_name': branch_name,
                'status': 'failed',
                'error': str(e)
            })

    # Log summary
    deleted_count = sum(1 for r in results if r['status'] == 'deleted')
    failed_count = sum(1 for r in results if r['status'] == 'failed')
    skipped_count = sum(1 for r in results if r['status'] == 'skipped')

    logger.info(f"Branch deletion summary - Deleted: {deleted_count}, Failed: {failed_count}, Skipped: {skipped_count}")

    return results
