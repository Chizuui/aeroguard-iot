// Push notifications are optional. Set FCM_SERVER_KEY + a topic to enable.
// Uses the legacy FCM HTTP endpoint so no extra SDK dependency is needed.
// ponytail: legacy endpoint; move to FCM HTTP v1 if Google retires it.

const SERVER_KEY = process.env.FCM_SERVER_KEY || '';
const TOPIC = process.env.FCM_TOPIC || 'aeroguard_alerts';

export function isPushEnabled(): boolean {
  return SERVER_KEY.length > 0;
}

export async function sendFireAlert(title: string, body: string): Promise<boolean> {
  if (!isPushEnabled()) {
    console.log(`[fcm] disabled, would send: ${title} - ${body}`);
    return false;
  }

  try {
    const response = await fetch('https://fcm.googleapis.com/fcm/send', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `key=${SERVER_KEY}`,
      },
      body: JSON.stringify({
        to: `/topics/${TOPIC}`,
        priority: 'high',
        notification: { title, body, sound: 'custom_siren' },
        data: { type: 'FIRE_ALERT' },
      }),
    });
    if (!response.ok) {
      console.error('[fcm] push rejected:', response.status, await response.text());
      return false;
    }
    return true;
  } catch (err) {
    console.error('[fcm] push failed:', err);
    return false;
  }
}
