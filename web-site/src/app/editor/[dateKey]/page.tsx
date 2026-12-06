import type { Metadata } from 'next';
import { RuledJournalEditor } from '@/components/RuledJournalEditor';

export async function generateMetadata({
  params,
}: {
  params: Promise<{ dateKey: string }>;
}): Promise<Metadata> {
  const { dateKey } = await params;
  return {
    title: `Journal • ${dateKey}`,
    description: `Daily ruled-paper trading journal entry for ${dateKey}.`,
  };
}

export default async function EditorPage({
  params,
}: {
  params: Promise<{ dateKey: string }>;
}) {
  const { dateKey } = await params;
  return <RuledJournalEditor dateKey={dateKey} />;
}
