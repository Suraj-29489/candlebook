'use client';

import React, { useMemo, useState } from 'react';
import Link from 'next/link';
import { Edit2, Plus, Tag as TagIcon, Trash2 } from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { NotebookPageCard } from '@/components/PaperCanvas';
import { useCandlebook } from '@/lib/CandlebookContext';
import { APP_CONSTANTS } from '@/lib/constants';
import { JournalTag } from '@/types/journal';

export default function TagsPage() {
  const { entries, tags, saveTag, deleteTag } = useCandlebook();
  const [name, setName] = useState('');
  const [color, setColor] = useState<string>(APP_CONSTANTS.tagColorHexes[0]);
  const [editingTag, setEditingTag] = useState<JournalTag | null>(null);
  const [editName, setEditName] = useState('');
  const [editColor, setEditColor] = useState<string>(
    APP_CONSTANTS.tagColorHexes[0]
  );

  const usageCount = useMemo(() => {
    const map: Record<string, number> = {};
    for (const entry of entries) {
      for (const id of entry.tagIds) {
        map[id] = (map[id] ?? 0) + 1;
      }
    }
    return map;
  }, [entries]);

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!name.trim()) return;
    await saveTag({ name: name.trim(), color });
    setName('');
  };

  const handleUpdate = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingTag || !editName.trim()) return;
    await saveTag({
      id: editingTag.id,
      name: editName.trim(),
      color: editColor,
    });
    setEditingTag(null);
  };

  return (
    <AppShell>
      <div className="mx-auto max-w-[920px] px-4 py-6 sm:px-7">
        <header className="mb-6">
          <h1 className="font-serif-editorial text-2xl font-bold text-[#432815] sm:text-3xl">
            Tags
          </h1>
          <p className="mt-0.5 text-sm text-[#8C6B51]">
            Organize setups, market conditions, and reflection themes
          </p>
        </header>

        {/* Create new tag card */}
        <NotebookPageCard className="mb-6 p-5 sm:p-6">
          <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
            Create New Tag
          </h2>
          <form onSubmit={handleCreate} className="mt-3 space-y-4">
            <div className="flex flex-wrap gap-3">
              <input
                type="text"
                value={name}
                onChange={(e) => setName(e.target.value)}
                placeholder="e.g. Trend Continuation, Patience, Overtrading..."
                className="min-w-[220px] flex-1 rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/55 px-3.5 py-2.5 text-sm text-[#432815] placeholder:text-[#B3987E] focus:border-[#704628] focus:outline-none"
              />
              <button
                type="submit"
                disabled={!name.trim()}
                className="inline-flex items-center gap-1.5 rounded-xl bg-[#704628] px-4 py-2.5 text-sm font-semibold text-[#FFF9F0] hover:bg-[#5D3920] disabled:opacity-50"
              >
                <Plus className="h-4 w-4" />
                <span>Add Tag</span>
              </button>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-semibold text-[#8C6B51]">
                Ink color:
              </span>
              {APP_CONSTANTS.tagColorHexes.map((hex) => (
                <button
                  key={hex}
                  type="button"
                  onClick={() => setColor(hex)}
                  style={{ backgroundColor: hex }}
                  aria-label={`Select color ${hex}`}
                  className={`h-7 w-7 rounded-full border-2 transition ${
                    color === hex
                      ? 'scale-110 border-[#432815] ring-2 ring-[#E2CAAB]'
                      : 'border-white/70 opacity-80 hover:opacity-100'
                  }`}
                />
              ))}
            </div>
          </form>
        </NotebookPageCard>

        {/* Tag list */}
        {tags.length === 0 ? (
          <NotebookPageCard className="flex flex-col items-center justify-center p-10 text-center">
            <TagIcon className="h-9 w-9 text-[#B3987E]" />
            <p className="font-serif-editorial mt-3 text-base font-bold text-[#432815]">
              No tags created yet
            </p>
            <p className="mt-1 text-xs text-[#8C6B51]">
              Add your first tag above to categorize entries across days.
            </p>
          </NotebookPageCard>
        ) : (
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            {tags.map((tag) => (
              <NotebookPageCard
                key={tag.id}
                className="flex items-center justify-between gap-3 p-4"
              >
                <Link
                  href={`/entries?tag=${encodeURIComponent(tag.id)}`}
                  className="flex min-w-0 flex-1 items-center gap-3"
                >
                  <span
                    style={{ backgroundColor: tag.color }}
                    className="h-4 w-4 shrink-0 rounded-full"
                  />
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-bold text-[#432815]">
                      {tag.name}
                    </p>
                    <p className="text-xs text-[#8C6B51]">
                      {usageCount[tag.id] ?? 0} entries
                    </p>
                  </div>
                </Link>

                <div className="flex items-center gap-1">
                  <button
                    type="button"
                    aria-label={`Edit ${tag.name}`}
                    onClick={() => {
                      setEditingTag(tag);
                      setEditName(tag.name);
                      setEditColor(tag.color);
                    }}
                    className="rounded-lg p-1.5 text-[#8C6B51] hover:bg-[#F0E1CC]"
                  >
                    <Edit2 className="h-4 w-4" />
                  </button>
                  <button
                    type="button"
                    aria-label={`Delete ${tag.name}`}
                    onClick={() => {
                      if (
                        window.confirm(
                          `Delete tag "${tag.name}"? Entries will keep their text.`
                        )
                      ) {
                        void deleteTag(tag);
                      }
                    }}
                    className="rounded-lg p-1.5 text-[#A64B3A] hover:bg-[#A64B3A]/10"
                  >
                    <Trash2 className="h-4 w-4" />
                  </button>
                </div>
              </NotebookPageCard>
            ))}
          </div>
        )}

        {/* Edit modal */}
        {editingTag && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-[#432815]/45 p-4">
            <NotebookPageCard className="w-full max-w-md p-6">
              <h2 className="font-serif-editorial text-lg font-bold text-[#432815]">
                Edit Tag
              </h2>
              <form onSubmit={handleUpdate} className="mt-4 space-y-4">
                <input
                  type="text"
                  value={editName}
                  onChange={(e) => setEditName(e.target.value)}
                  className="w-full rounded-xl border border-[#D6BE9F] bg-[#F4E9D9]/55 px-3.5 py-2 text-sm text-[#432815] focus:border-[#704628] focus:outline-none"
                />
                <div className="flex flex-wrap gap-2">
                  {APP_CONSTANTS.tagColorHexes.map((hex) => (
                    <button
                      key={hex}
                      type="button"
                      onClick={() => setEditColor(hex)}
                      style={{ backgroundColor: hex }}
                      className={`h-7 w-7 rounded-full border-2 ${
                        editColor === hex
                          ? 'scale-110 border-[#432815]'
                          : 'border-white/70'
                      }`}
                    />
                  ))}
                </div>
                <div className="flex justify-end gap-2">
                  <button
                    type="button"
                    onClick={() => setEditingTag(null)}
                    className="rounded-xl border border-[#D6BE9F] px-4 py-2 text-xs font-semibold text-[#68472E]"
                  >
                    Cancel
                  </button>
                  <button
                    type="submit"
                    className="rounded-xl bg-[#704628] px-4 py-2 text-xs font-semibold text-[#FFF9F0]"
                  >
                    Save Changes
                  </button>
                </div>
              </form>
            </NotebookPageCard>
          </div>
        )}
      </div>
    </AppShell>
  );
}
